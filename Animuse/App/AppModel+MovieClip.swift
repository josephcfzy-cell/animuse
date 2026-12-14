import Foundation
#if canImport(AVFoundation) && canImport(UIKit) && !ANIMUSE_CONTROLLER_HOST
@preconcurrency import AVFoundation
import UIKit
#endif

extension StudioMovie {
    /// A PCM block has its *asset* presentation timestamp. Never concatenate
    /// packets blindly: leading silence and edit-list gaps must remain audible
    /// as silence. Reject overlaps, malformed packets and empty selections.
    struct PCM {
        let range: Range<Int>
        private(set) var bytes: Data
        private(set) var decoded = 0
        private var end: Int?
        init(_ range: Range<Int>) throws {
            guard range.lowerBound >= 0, range.upperBound <= 48_000*864_001,
                  (1...1_440_000).contains(range.count) else { throw Problem.audio }
            self.range = range
            bytes = Data(count:range.count*4)
        }
        mutating func add(_ data:Data, frame:Int) throws {
            guard !data.isEmpty, data.count % 4 == 0, data.count <= 8*1024*1024,
                  (-48_000*60...48_000*864_001).contains(frame) else { throw Problem.audio }
            let stop = frame+data.count/4
            let begin = max(range.lowerBound,frame), finish = min(stop,range.upperBound)
            guard begin < finish else { return }
            if let end, begin < end { throw Problem.audio }
            let index = (begin-range.lowerBound)*4, base = data.startIndex+(begin-frame)*4
            let length = (finish-begin)*4
            bytes.replaceSubrange(index..<(index+length),with:data[base..<(base+length)])
            decoded += finish-begin; end = finish
        }

        /// Tape-speed audio, channel order preserved. 100% uses exact PCM16;
        /// other speeds use a bounded 100-phase, 24-tap windowed sinc. Scale
        /// the low-pass cutoff when decimating, including in reverse.
        func wave(frames:Int, percent:Int) throws -> Data {
            guard decoded > 0, (1...1_440_000).contains(frames), (-800...800).contains(percent),
                  abs(percent) >= 13 else { throw Problem.audio }
            let n = range.count, rate = abs(percent)
            var output = Data()
            output.reserveCapacity(44+frames*4)
            func word(_ x:Int,_ length:Int = 4) {
                for i in 0..<length { output.append(UInt8(truncatingIfNeeded:x >> (i*8))) }
            }
            output.append(contentsOf:"RIFF".utf8); word(36+frames*4)
            output.append(contentsOf:"WAVEfmt ".utf8); word(16); word(1,2); word(2,2)
            word(48_000); word(192_000); word(4,2); word(16,2)
            output.append(contentsOf:"data".utf8); word(frames*4)
            if percent == 100 && n == frames { output.append(bytes); return output }
            var kernel = [Double]()
            if rate != 100 {
                let cutoff = min(1,100/Double(rate))
                for phase in 0..<100 {
                    var weights = [Double]()
                    for tap in -11...12 {
                        let x = Double(tap)-Double(phase)/100
                        let a = x * .pi * cutoff
                        let sinc = a == 0 ? 1 : sin(a)/a
                        let weight = 0.5+0.5*cos(.pi*x/12)
                        weights.append(weight*sinc)
                    }
                    let sum = weights.reduce(0,+)
                    kernel.append(contentsOf:weights.map { $0/sum })
                }
            }
            var block = Data(count:frames*4)
            try bytes.withUnsafeBytes { (source:UnsafeRawBufferPointer) in
                try block.withUnsafeMutableBytes { (dest:UnsafeMutableRawBufferPointer) in
                    func ix(_ f:Int) -> Int {
                        let i = min(n-1,max(0,f))
                        return 4*(percent < 0 ? n-1-i : i)
                    }
                    for i in 0..<frames {
                        if i % 2048 == 0 { try Task.checkCancellation() }
                        if rate == 100 {
                            if i < n {
                                let v = source.loadUnaligned(fromByteOffset:ix(i),as:UInt32.self)
                                dest.storeBytes(of:v,toByteOffset:i*4,as:UInt32.self)
                            }
                        } else {
                            let center = i*rate/100, offset = (i*rate%100)*24
                            var left = 0.0, right = 0.0
                            for j in 0..<24 {
                                let k = ix(center+j-11), w = kernel[offset+j]
                                left += Double(Int16(littleEndian:source.loadUnaligned(fromByteOffset:k,as:Int16.self)))*w
                                right += Double(Int16(littleEndian:source.loadUnaligned(fromByteOffset:k+2,as:Int16.self)))*w
                            }
                            let l = Int16(clamping:Int(left.rounded())).littleEndian
                            let r = Int16(clamping:Int(right.rounded())).littleEndian
                            dest.storeBytes(of:l,toByteOffset:i*4,as:Int16.self)
                            dest.storeBytes(of:r,toByteOffset:i*4+2,as:Int16.self)
                        }
                    }
                }
            }
            output.append(block); return output
        }
    }

    /// No destination can come from a file, a model, or the original project.
    /// Only acceptMedia may install this fresh audio source. Cancel and stale
    /// requests produce no files, not even an unused mixer source.
    struct Stem {
        /// Install the unscaled source, never the audition. Calling stage
        /// repeatedly or cancelling it cannot accumulate WSOLA generations.
        let wav:Data
        let audition:Data
        let name = "movie-" + UUID().uuidString + ".wav"
        let id:UUID
        init(wav:Data,id:UUID,pitchFrames:Int? = nil) throws {
            self.wav = wav; self.id = id
            guard let frames = pitchFrames, wav.count != 44 + frames*4 else { audition = wav; return }
            guard let source = VoiceSamples.decodeWAV(wav,sampleRate:48_000,channels:2),
                  AudioArrangement.Clip.validStretch(source:source.count/2,output:frames) else { throw Problem.pitch }
            let track = AudioTrack(fileName:name,displayName:"电影原声试听",duration:Double(source.count/2)/48_000)
            var clip = AudioArrangement.Clip(id:id,source:track)
            clip.stretchedSamples = frames
            var solo = AudioArrangement()
            solo.clips = [clip]
            let heard = try AudioMixEngine.render(solo,duration:Double(frames)/48_000) { _,range,consume in
                guard range == 0..<(source.count/2) else { throw Problem.audio }
                try consume(source)
            }
            audition = try VoiceSamples.encodeWAV(heard.samples,sampleRate:48_000,channels:2)
        }
        func install(for project:Project,in directory:URL) throws {
            guard directory.isFileURL, let mix = project.audioArrangement,
                  mix.clips.contains(where:{ $0.id == id && $0.source.fileName == name }),
                  name != project.audio?.fileName else { throw Problem.conflict }
            var budget = ProjectPack.mixerByteLimit-wav.count
            for item in Set(mix.fileClips.map({ $0.source.fileName })) where item != name {
                guard ProjectFile.isFileName(item), let attrs = try? FileManager.default.attributesOfItem(atPath:directory.appendingPathComponent(item).path),
                      attrs[.type] as? FileAttributeType == .typeRegular,
                      let size = (attrs[.size] as? NSNumber)?.intValue, size > 0 else { throw AudioArrangement.Problem.invalidSource }
                guard size <= budget else { throw AudioArrangement.Problem.limit }
                budget -= size
            }
            let target = directory.appendingPathComponent(name)
            try wav.write(to:target,options:.withoutOverwriting)
        }
    }
    struct Decode {
        var frames: [ImageSequence.Frame] = []
        var pcm: PCM?
    }
    struct Candidate {
        let proposed:Project
        let focus:UUID
        let start:Double
        let summary:String
        let stem:Stem?
    }

    func stage(files:[URL],in original:Project) async throws -> Candidate {
        let plan = try schedule(in:original)
        var media = Decode(), stamp:MediaIdentity?
        if importing || sound {
            guard files.count == 1, let url = files.first, url.isFileURL,
                  ["mov","mp4","m4v"].contains(url.pathExtension.lowercased()) else { throw StudioMedia.Issue.source }
            let input = try PortableMediaFiles.snapshot(url)
            guard ["mov","mp4","m4v"].contains(input.suffix) else { throw StudioMedia.Issue.source }
            if !importing, input.stamp != plan.reel?.externalMedia { throw PortableMedia.Problem.mismatch }
            stamp = input.stamp
            #if ANIMUSE_CONTROLLER_HOST
            media = try await MovieFixtureHost.decode(input,plan:plan,sound:sound)
            #elseif canImport(AVFoundation) && canImport(UIKit)
            media = try await decodeApple(input,plan:plan)
            #else
            throw StudioMedia.Issue.format
            #endif
        } else if !files.isEmpty { throw StudioMedia.Issue.source }
        try Task.checkCancellation()
        var p = original, window = plan.window
        let focus: UUID
        if importing {
            guard media.frames.count == plan.source.count, let first = media.frames.first,
                  first.width > 0, first.height > 0, max(first.width,first.height) <= 900,
                  media.frames.allSatisfy({ $0.width == first.width && $0.height == first.height }),
                  media.frames.reduce(0,{ $0+$1.pngBase64.utf8.count }) <= 128*1024*1024 else { throw StudioMedia.Issue.bounds }
            let n = Self.reels(in:p).count+1
            let label = "电影片段 \(n)"
            let name = p.layers.contains(where:{ $0.name == label }) ? label+" "+UUID().uuidString.prefix(6) : label
            let fps = p.fps
            guard let layer = ImageSequence.build(project:&p,frames:media.frames,fps:fps,hold:1,name:String(name)) else {
                throw Problem.source
            }
            focus = layer.id
            try PortableMedia.identifyVideo(focus,in:&p,fps:fps,hold:1,stamp:stamp,originFrame:plan.source.originFrame)
        } else {
            guard let reel = plan.reel else { throw Problem.source }
            focus = reel.id
        }
        p.duration = max(original.duration,plan.span.end)
        var stem:Stem?
        if sound {
            guard let pcm = media.pcm, pcm.range == plan.pcmRange else { throw Problem.audio }
            // Preserve both channels sample-for-sample. Reverse playback
            // reverses stereo frames, never individual channel samples.
            let count = pitch ? plan.pcmRange.count : plan.pcmCount
            let speed = pitch ? (percent < 0 ? -100 : 100) : percent
            let wav = try pcm.wave(frames:count,percent:speed)
            let id = window.sound ?? UUID(), prepared = try Stem(wav:wav,id:id,pitchFrames:window.pitchFrames)
            try Task.checkCancellation()
            let signature = PortableMedia.fingerprint(wav)
            var track = AudioTrack(fileName:prepared.name,displayName:"电影原声",duration:Double(count)/48_000)
            track.externalMedia = signature
            var mix = p.audioArrangement ?? AudioArrangement()
            if importing {
                if let master = p.audio, !mix.containsCurrentMaster(master) { mix.clips.append(.init(source:master)) }
                mix.clips.append(.init(id:id,source:track,start:plan.span.start))
                var lane = Layer(name:"电影原声 \(mix.clips.count)",kind:.group,order:p.maxOrder+1)
                if p.layers.contains(where:{ $0.name == lane.name }) { lane.name += " "+String(id.uuidString.prefix(6)) }
                lane.stageLane = .audio(clip:id)
                p.layers.append(lane)
            } else {
                guard let i = mix.clips.firstIndex(where:{ $0.id == id }) else { throw Problem.conflict }
                let old = mix.clips[i]
                mix.clips[i] = .init(id:id,source:track,start:plan.span.start,gain:old.gain,muted:old.muted,pan:old.pan)
                // The new source clock cannot inherit clip keys, but its
                // destination and project-clock bus curves stay intact.
                mix.clips[i].busID = old.busID
            }
            if pitch && count != plan.pcmCount {
                guard let i = mix.clips.firstIndex(where:{ $0.id == id }) else { throw Problem.conflict }
                mix.clips[i].stretchedSamples = plan.pcmCount
            }
            mix.needsRender = true
            try mix.validate()
            p.audioArrangement = mix
            stem = prepared
            window.sound = id; window.soundStamp = signature
        } else if p.duration != original.duration, p.audioArrangement != nil {
            p.audioArrangement?.needsRender = true
        }
        guard let i = p.layerIndex(focus) else { throw Problem.source }
        let play = StageLane.Playback(rate:Double(abs(percent))/100,window:window)
        p.layers[i].stageLane = .video(span:plan.span,playback:play)
        var summary = "视频轨 \(importing ? Self.reels(in:p).count : slot) · 工程第 \(destination)–\(plan.stop-1) 帧（\(p.frameClock.label) fps）· "
        summary += (percent < 0 ? "倒放" : "正放") + "\(abs(percent))%。"
        if p.duration > original.duration { summary += "工程延长至 \(plan.stop) 帧。" }
        if sound {
            if pitch { summary += "保持音高，保留 \(plan.pcmRange.count) 个原速采样帧。" }
            summary += "原声 \(plan.pcmCount) 个双声道采样帧（48 kHz），与画面同时入点。请到混音台试听并应用，现有主音轨未更换。"
        } else if p.duration > original.duration && p.audioArrangement != nil { summary += "工程延长后须重新应用混音。" }
        return Candidate(proposed:p,focus:focus,start:plan.span.start,summary:summary,stem:stem)
    }
}

#if canImport(AVFoundation) && canImport(UIKit) && !ANIMUSE_CONTROLLER_HOST
extension StudioMovie {
    /// Decode one bounded local snapshot. No host decoder, ffmpeg, model,
    /// reference bookmark, or user-controlled destination in the app.
    private func decodeApple(_ input:PortableMediaFiles.Snapshot,plan:Schedule) async throws -> Decode {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:folder) }
        let file = folder.appendingPathComponent("movie."+input.suffix)
        try input.bytes.write(to:file,options:.withoutOverwriting)
        let asset = AVURLAsset(url:file,options:[AVURLAssetPreferPreciseDurationAndTimingKey:true,
                                               AVURLAssetReferenceRestrictionsKey:NSNumber(value:AVAssetReferenceRestrictions.forbidAll.rawValue),
                                               AVURLAssetAllowsCellularAccessKey:false,
                                               AVURLAssetAllowsExpensiveNetworkAccessKey:false,
                                               AVURLAssetAllowsConstrainedNetworkAccessKey:false])
        let video = try await asset.loadTracks(withMediaType:.video)
        guard video.count == 1, let track = video.first else { throw Problem.source }
        let range = try await track.load(.timeRange)
        let m = plan.source, clock = m.frameClock
        func stamp(_ index:Int) -> CMTime {
            CMTime(value:Int64(m.sourceFrame(index)*clock.denominator),timescale:CMTimeScale(clock.numerator))
        }
        guard range.start.isNumeric, range.end.isNumeric,
              CMTimeCompare(stamp(plan.window.first),range.start) >= 0,
              CMTimeCompare(stamp(plan.window.last),range.end) < 0 else { throw Problem.range }
        var decoded = Decode()
        if importing {
            let generator = AVAssetImageGenerator(asset:asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width:900,height:900)
            generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
            var budget = 128*1024*1024
            for index in 0..<m.count {
                try Task.checkCancellation()
                let cg = try await generator.image(at:stamp(index)).image
                guard let png = Exporter.pngData(cg) else { throw StudioMedia.Issue.format }
                let payload = png.base64EncodedString()
                budget -= payload.utf8.count
                guard budget >= 0 else { throw StudioMedia.Issue.bounds }
                decoded.frames.append(.init(name:"画面 \(index)",pngBase64:payload,width:Double(cg.width),height:Double(cg.height)))
            }
        }
        if sound {
            let tracks = try await asset.loadTracks(withMediaType:.audio)
            guard let audio = tracks.first else { throw Problem.audio }
            decoded.pcm = try Self.readPCM(asset,track:audio,range:plan.pcmRange)
        }
        return decoded
    }

    private static func readPCM(_ asset:AVURLAsset,track:AVAssetTrack,range:Range<Int>) throws -> PCM {
        let reader = try AVAssetReader(asset:asset)
        reader.timeRange = CMTimeRange(start:CMTime(value:Int64(range.lowerBound),timescale:48_000),
                                       duration:CMTime(value:Int64(range.count),timescale:48_000))
        let settings:[String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:48_000,
            AVNumberOfChannelsKey:2,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,
            AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false]
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Problem.audio }
        reader.add(output)
        guard reader.startReading() else { throw Problem.audio }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var pcm = try PCM(range), packets = 0
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            packets += 1
            let stamp = CMSampleBufferGetPresentationTimeStamp(sample)
            guard packets <= 65_536, stamp.isNumeric,
                  let desc = CMSampleBufferGetFormatDescription(sample),
                  let format = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
                  format.mSampleRate == 48_000, format.mBytesPerFrame == 4,
                  format.mChannelsPerFrame == 2, format.mBitsPerChannel == 16,
                  let block = CMSampleBufferGetDataBuffer(sample) else { throw Problem.audio }
            let bytes = CMBlockBufferGetDataLength(block)
            guard (4...8*1024*1024).contains(bytes), bytes%4 == 0,
                  bytes/4 == CMSampleBufferGetNumSamples(sample) else { throw Problem.audio }
            var data = Data(count:bytes)
            let status = data.withUnsafeMutableBytes { (ptr:UnsafeMutableRawBufferPointer) -> OSStatus in
                guard let base = ptr.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:bytes,destination:base)
            }
            guard status == 0 else { throw Problem.audio }
            let start = CMTimeConvertScale(stamp,timescale:48_000,method:.roundHalfAwayFromZero)
            try pcm.add(data,frame:Int(start.value))
        }
        guard reader.status == .completed, pcm.decoded > 0 else { throw Problem.audio }
        return pcm
    }
}
#endif
