import Foundation

/// Réglages de compression vidéo choisis dans l'interface.
struct VideoOptions: Equatable {
    var maxHeight: Int? = nil        // nil = résolution d'origine
    var targetMB: Double? = nil      // nil = qualité constante (CRF)
    var hardware = false             // encodeur de la puce Apple (VideoToolbox)
    var fps: Int? = nil              // nil = cadence d'origine
    var removeAudio = false
}

/// Vidéo, audio, sous-titres, GIF animés : tout passe par ffmpeg.
enum MediaEngine {
    static var ffmpeg: String? { Tools.find("ffmpeg") }
    static var ffprobe: String? { Tools.find("ffprobe") }

    static func duration(of url: URL) async -> Double? {
        guard let ffprobe else { return nil }
        let out = try? await Shell.run(ffprobe, ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", url.path])
        return out.flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    static func convert(_ input: URL, to output: URL, format: OutputFormat, quality: Quality,
                        options: VideoOptions = VideoOptions(),
                        progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let ffmpeg else {
            throw ConversionError("ffmpeg introuvable. Installe-le : brew install ffmpeg")
        }
        let total = await duration(of: input) ?? 0
        let isVideo = format.engine == "vid" && format.id != "vid.gif"

        // Poids cible -> débit vidéo (kbit/s) = poids total / durée - débit audio.
        var videoKbps: Int? = nil
        if isVideo, let mb = options.targetMB, mb > 0 {
            guard total > 0 else { throw ConversionError("Durée inconnue : impossible de viser un poids") }
            let audioKbps = options.removeAudio ? 0.0 : (quality == .small ? 96.0 : 128.0)
            let kbps = mb * 8192 / total - audioKbps
            if kbps < 80 { throw ConversionError("Poids cible trop petit pour cette durée (minimum ≈ \(Int(((80 + audioKbps) * total / 8192).rounded(.up))) Mo)") }
            videoKbps = Int(kbps * 0.97) // marge pour l'en-tête du conteneur
        }

        let codec = codecArgs(format: format, quality: quality, options: options, videoKbps: videoKbps)
        let twoPass = videoKbps != nil && codec.contains("libx264")

        func run(_ extra: [String], out: String, weight: Double, offset: Double) async throws {
            let args = ["-hide_banner", "-y", "-nostdin", "-loglevel", "error", "-i", input.path]
                + codec + extra + ["-progress", "pipe:1", "-nostats", out]
            try await Shell.run(ffmpeg, args) { line in
                guard total > 0, line.hasPrefix("out_time_us=") else { return }
                if let us = Double(line.split(separator: "=").last ?? "") {
                    progress(offset + weight * min(max(us / 1_000_000 / total, 0), 1))
                }
            }
        }

        if twoPass {
            // Deux passes : la première analyse, la seconde répartit le débit -> poids tenu et meilleure image.
            let tmp = try Paths.tempDir()
            defer { try? FileManager.default.removeItem(at: tmp) }
            let log = tmp.appendingPathComponent("pass").path
            try await run(["-pass", "1", "-passlogfile", log, "-an", "-f", "null"], out: "/dev/null", weight: 0.4, offset: 0)
            try await run(["-pass", "2", "-passlogfile", log], out: output.path, weight: 0.6, offset: 0.4)
        } else {
            try await run([], out: output.path, weight: 1, offset: 0)
        }
    }

    // MARK: Réglages par format

    private static func q(_ quality: Quality, _ high: String, _ mid: String, _ low: String) -> String {
        switch quality { case .high: return high; case .balanced: return mid; case .small: return low }
    }

    /// Filtre d'image : hauteur maximale, cadence, dimensions paires (obligatoires en 4:2:0).
    private static func videoFilter(_ o: VideoOptions) -> String {
        var parts: [String] = []
        if let fps = o.fps { parts.append("fps=\(fps)") }
        if let h = o.maxHeight {
            parts.append("scale=-2:'trunc(min(\(h)\\,ih)/2)*2':flags=lanczos")
        } else {
            parts.append("scale=trunc(iw/2)*2:trunc(ih/2)*2")
        }
        return parts.joined(separator: ",")
    }

    static func codecArgs(format: OutputFormat, quality: Quality, options: VideoOptions = VideoOptions(), videoKbps: Int? = nil) -> [String] {
        let evenScale = videoFilter(options)
        let abr = videoKbps != nil ? (quality == .small ? "96k" : "128k") : q(quality, "256k", "192k", "128k")
        // Débit cible (poids visé) ou qualité constante.
        func rate(_ crf: String) -> [String] {
            if let k = videoKbps { return ["-b:v", "\(k)k", "-maxrate", "\(Int(Double(k) * 1.5))k", "-bufsize", "\(k * 2)k"] }
            return ["-crf", crf]
        }
        let hwQ = q(quality, "70", "58", "45")
        func hw(_ enc: String) -> [String] {
            ["-c:v", enc] + (videoKbps.map { k -> [String] in
                // VideoToolbox dépasse le débit demandé d'environ 13 % : plafond + marge, mesurés sur ce Mac.
                let t = Int(Double(k) * 0.87)
                return ["-b:v", "\(t)k", "-maxrate", "\(t)k", "-bufsize", "\(k * 2)k"]
            } ?? ["-q:v", hwQ]) + ["-pix_fmt", "yuv420p", "-vf", evenScale]
        }
        let x264 = options.hardware ? hw("h264_videotoolbox")
            : ["-c:v", "libx264", "-preset", quality == .small ? "slow" : "medium"] + rate(q(quality, "18", "23", "28")) + ["-pix_fmt", "yuv420p", "-vf", evenScale]
        let aac = options.removeAudio ? ["-an"] : ["-c:a", "aac", "-b:a", abr]
        let common = ["-sn", "-dn"]

        switch format.id {
        // Vidéo
        case "vid.mp4", "vid.m4v":
            return common + x264 + aac + ["-movflags", "+faststart"]
        case "vid.mp4-hevc":
            let x265 = options.hardware ? hw("hevc_videotoolbox")
                : ["-c:v", "libx265", "-preset", "medium"] + rate(q(quality, "20", "26", "30")) + ["-pix_fmt", "yuv420p", "-vf", evenScale]
            return common + x265 + ["-tag:v", "hvc1"] + aac + ["-movflags", "+faststart"]
        case "vid.mp4-av1":
            return common + ["-c:v", "libsvtav1", "-preset", "8"] + rate(q(quality, "26", "34", "42")) + ["-pix_fmt", "yuv420p", "-vf", evenScale] + aac + ["-movflags", "+faststart"]
        case "vid.mov":
            return common + x264 + aac
        case "vid.mov-prores":
            return common + ["-c:v", "prores_ks", "-profile:v", "3", "-pix_fmt", "yuv422p10le", "-c:a", "pcm_s16le"]
        case "vid.mkv":
            return ["-dn"] + x264 + aac
        case "vid.webm":
            let vp9Rate = videoKbps.map { ["-b:v", "\($0)k"] } ?? ["-b:v", "0", "-crf", q(quality, "28", "33", "40")]
            return common + ["-c:v", "libvpx-vp9", "-pix_fmt", "yuv420p", "-vf", evenScale] + vp9Rate + ["-row-mt", "1", "-deadline", "good", "-cpu-used", "2"]
                + (options.removeAudio ? ["-an"] : ["-c:a", "libopus", "-b:a", q(quality, "192k", "128k", "96k")])
        case "vid.avi":
            return common + ["-c:v", "mpeg4", "-vtag", "xvid", "-q:v", q(quality, "2", "4", "7"), "-vf", evenScale, "-c:a", "libmp3lame", "-q:a", q(quality, "0", "2", "5")]
        case "vid.wmv":
            return common + ["-c:v", "wmv2", "-q:v", q(quality, "2", "4", "7"), "-c:a", "wmav2", "-b:a", abr]
        case "vid.flv":
            return common + x264 + aac
        case "vid.mpg":
            return common + ["-c:v", "mpeg2video", "-q:v", q(quality, "2", "4", "7"), "-vf", evenScale, "-c:a", "mp2", "-b:a", abr, "-f", "vob"]
        case "vid.ts":
            return common + x264 + aac + ["-f", "mpegts"]
        case "vid.3gp":
            return common + ["-c:v", "libx264", "-profile:v", "baseline", "-crf", q(quality, "23", "27", "31"), "-pix_fmt", "yuv420p", "-vf", "scale=-2:'min(480,ih)'", "-c:a", "aac", "-b:a", "96k", "-ac", "1"]
        case "vid.gif":
            let width = q(quality, "960", "640", "420")
            let fps = q(quality, "20", "15", "10")
            return ["-an", "-sn", "-vf", "fps=\(fps),scale='min(\(width),iw)':-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a", "-loop", "0"]

        // Audio (on retire la vidéo, pochettes comprises)
        case "aud.mp3":
            return ["-vn", "-sn", "-c:a", "libmp3lame", "-q:a", q(quality, "0", "2", "5")]
        case "aud.m4a":
            return ["-vn", "-sn", "-c:a", "aac", "-b:a", abr]
        case "aud.m4r":
            return ["-vn", "-sn", "-t", "40", "-c:a", "aac", "-b:a", abr, "-f", "ipod"]
        case "aud.aac":
            return ["-vn", "-sn", "-c:a", "aac", "-b:a", abr, "-f", "adts"]
        case "aud.m4a-alac":
            return ["-vn", "-sn", "-c:a", "alac"]
        case "aud.wav":
            return ["-vn", "-sn", "-c:a", q(quality, "pcm_s24le", "pcm_s16le", "pcm_s16le")]
        case "aud.aiff":
            return ["-vn", "-sn", "-c:a", q(quality, "pcm_s24be", "pcm_s16be", "pcm_s16be")]
        case "aud.flac":
            return ["-vn", "-sn", "-c:a", "flac", "-compression_level", "8"]
        case "aud.opus":
            return ["-vn", "-sn", "-c:a", "libopus", "-b:a", q(quality, "192k", "128k", "96k")]
        case "aud.ogg":
            return ["-vn", "-sn", "-c:a", "vorbis", "-strict", "-2", "-ac", "2", "-q:a", q(quality, "8", "5", "3")]
        case "aud.wma":
            return ["-vn", "-sn", "-c:a", "wmav2", "-b:a", abr]
        case "aud.ac3":
            return ["-vn", "-sn", "-c:a", "ac3", "-b:a", q(quality, "448k", "384k", "192k")]
        case "aud.caf":
            return ["-vn", "-sn", "-c:a", "alac"]
        case "aud.mka":
            return ["-vn", "-sn", "-c:a", "flac"]

        // Image clé d'une vidéo
        case "frame.jpg":
            return ["-an", "-sn", "-vf", "thumbnail=100", "-frames:v", "1", "-q:v", q(quality, "1", "3", "6"), "-update", "1"]
        case "frame.png":
            return ["-an", "-sn", "-vf", "thumbnail=100", "-frames:v", "1", "-update", "1"]

        // Sous-titres : ffmpeg choisit l'encodeur d'après l'extension
        case "sub.srt", "sub.vtt", "sub.ass", "sub.ssa":
            return []
        default:
            return []
        }
    }
}
