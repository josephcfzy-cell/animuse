import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

/// Decode against a frozen editor snapshot. Neither choosing files nor
/// previewing them mutates the document, starts playback or contacts a model.
struct StudioMediaApproval: View {
    @EnvironmentObject private var vm:AppModel
    let handoff:StudioHandoff
    let request:StudioMedia.Request
    @State private var choosing = false
    @State private var basket = PortableMediaFiles.Selection()
    @State private var follow = false
    @Environment(\.scenePhase) private var phase
    @State private var work:Task<Void,Never>?
    @State private var review:StudioMedia.Review?
    @State private var message = ""
    @State private var player: AVAudioPlayer?

    private var allowed:[UTType] {
        switch request.mode {
        case .routeBind,.routeRefresh: return [.image,.movie,.video,.audio]
        case .psd,.psdUpdate,.psdMerge,.psdArchive: return [UTType(filenameExtension:"psd") ?? .data]
        case .svg,.svgArt: return [.svg]
        case .video,.movie,.movieSound,.moviePitch,.videoSync,.videoPitch: return [.mpeg4Movie,.quickTimeMovie,UTType(filenameExtension:"m4v") ?? .movie]
        default: return [.png]
        }
    }
    private func stage(_ urls:[URL],assignments:[PortableMedia.Target:Int] = [:]) {
        guard work == nil else { return }
        player?.stop(); player = nil
        review = nil; follow = false; message = ""
        work = Task { @MainActor in
            defer { work = nil }
            do {
                let ready = try await vm.stageMedia(handoff,files:urls,assignments:assignments,allowPSDReconnect:request.mode == .psdUpdate)
                if !Task.isCancelled { review = ready }
            } catch is CancellationError {} catch {
                // Keep provider URLs or other source metadata out of chat.
                message = (error as? LocalizedError)?.errorDescription ?? "未能读取所选素材。"
            }
        }
    }
    private func confirmation(_ review:StudioMedia.Review) -> String {
        if request.mode == .psdArchive { return "确认合并并隐藏归档 \(review.archivedMedia.count) 项" }
        if request.mode == .psdMerge { return "确认合并新增图层和源顺序" }
        return review.reconnectsPSD ? "确认连接当前 PSD" : "确认应用到工程"
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text(verbatim:request.explanation)
                Text("只在本机解码，所选文件不会发给模型。确认前不写入工程。")
                    .font(.footnote).foregroundStyle(.secondary)
                if request.portable {
                    if review == nil {
                        PortableSelectionControls(selection:$basket,registering:request.mode == .routeBind,
                            entries:PortableMedia.entries(in:vm.project),prefix:"studioMedia",
                            add:{ choosing = true },
                            preview:{ stage(basket.urls,assignments:basket.assignments) })
                            .disabled(!vm.mediaReady(handoff) || work != nil)
                    } else {
                        Button("返回修改已选素材") { review = nil; follow = false; message = "" }
                            .accessibilityIdentifier("studioMedia.revise")
                    }
                } else if request.needsPicker {
                    Button(review == nil ? "选择素材并预演" : "重新选择素材") { choosing = true }
                        .accessibilityIdentifier("studioMedia.choose")
                        .disabled(!vm.mediaReady(handoff) || work != nil)
                }
                if work != nil { ProgressView("正在准备预演…") }
                if !message.isEmpty { Text(verbatim:message).foregroundStyle(.red) }
                if let review {
                    Text(verbatim:review.summary).font(.headline)
                    if request.structuralPSD {
                        if !review.archivedMedia.isEmpty {
                            Text("以下图层不再跟随源文件。打开「归档画稿」组的眼睛即可重新显示；外部同名层回来时将按新层处理。")
                                .font(.footnote)
                            DisclosureGroup("核对 \(review.archivedMedia.count) 项本机归档（含组和蒙版）") {
                                LazyVStack(alignment:.leading) {
                                    ForEach(review.archivedMedia.indices,id:\.self) { i in
                                        Text(verbatim:review.archivedMedia[i]).font(.callout)
                                    }
                                }
                            }.accessibilityIdentifier("studioMedia.psdArchive.changes")
                        }
                        DisclosureGroup("查看合并后的源层序（从底到顶）") {
                            ForEach(review.affectedMedia.indices,id:\.self) { i in
                                Text(verbatim:review.affectedMedia[i]).font(.callout)
                            }
                        }.accessibilityIdentifier("studioMedia.psdMerge.changes")
                        Text("今后的自动刷新仍只换像素。再次增层、移除或调序，必须重新选择文件并确认合并。")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if review.canFollow {
                        ForEach(review.affectedMedia.indices,id:\.self) { i in
                            Text(verbatim:review.affectedMedia[i]).font(.callout)
                        }
                    }
                    if review.canFollow {
                        Toggle("确认后在前台监看所选文件",isOn:$follow)
                            .accessibilityIdentifier("studioMedia.monitor")
                        Text(review.followsPSD
                            ? "默认关闭。开启后，本窗口只从选中的 PSD 自动更新匹配的像素，保留动画。源路径或结构冲突会停止。退到后台、换工程、撤销或在「媒体管理」停止后不再刷新。"
                            : "此选项默认关闭。开启后允许本窗口自动替换已选文件的新版本；退到后台、换工程或撤销停止。任何新确认的跨机操作或 PSD 连接结束此前的监看。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    MediaCompare(review:review).id(review.focusKey)
                    if let stem = review.movieStem {
                        Button("试听本次原声（未叠加工程混音）") {
                            do {
                                player?.stop()
                                let next = try AVAudioPlayer(data:stem.audition)
                                guard next.play() else { throw StudioMovie.Problem.audio }
                                player = next
                            } catch { message = "原声试听失败，未改动工程。" }
                        }.accessibilityIdentifier("movie.audition")
                        Button("停止试听") { player?.stop() }
                    }
                    Button(confirmation(review)) {
                        player?.stop()
                        do { try vm.acceptMedia(handoff,review:review,follow:follow) }
                        catch { message = error.localizedDescription }
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("studioMedia.apply")
                    .disabled(!vm.mediaReady(handoff) || (review.reconnectsPSD && !follow))
                }
                if !vm.mediaReady(handoff) {
                    Text("工程或编辑状态已变更，请取消后重试。").foregroundStyle(.red)
                }
            }.padding().frame(maxWidth:.infinity,alignment:.leading)
        }
        .navigationTitle("本机素材预演")
        .onAppear { if !request.needsPicker && review == nil && work == nil { stage([]) } }
        .onDisappear { work?.cancel(); player?.stop() }
        .onChange(of:phase) { _,newPhase in
            if newPhase == .background && (request.portable || request.mode == .psd || request.mode == .psdUpdate || request.structuralPSD) {
                work?.cancel(); review = nil; follow = false; basket = .init()
            }
        }
        .fileImporter(isPresented:$choosing,allowedContentTypes:allowed,allowsMultipleSelection:request.mode == .sequence || request.portable) { result in
            switch result {
            case .success(let files):
                if request.portable {
                    guard vm.mediaReady(handoff), work == nil, review == nil else { return }
                    do { try basket.append(files); message = "" }
                    catch { message = error.localizedDescription }
                } else { stage(files) }
            case .failure: message = "未选取可用文件。"
            }
        }
    }
}

private struct MediaCompare:View {
    @EnvironmentObject private var vm:AppModel
    let review:StudioMedia.Review
    @State private var original = false
    @State private var time:Double
    @State private var frame:UIImage?
    @State private var failed = false
    @State private var painter = ReviewPainter()
    private struct Sample:Equatable { let time:Double; let original:Bool }
    private var sample:Sample { .init(time:time,original:original) }
    init(review:StudioMedia.Review) {
        self.review = review
        _time = State(initialValue:review.previewTime)
    }
    var body:some View {
        Picker("素材画面对照",selection:$original) {
            Text("原工程").tag(true)
            Text("预演结果").tag(false)
        }.pickerStyle(.segmented)
        ZStack {
            Checkerboard()
            if let frame {
                Image(uiImage:frame).resizable().scaledToFit().accessibilityLabel(original ? "原工程画面" : "素材预演画面")
            } else if failed { Text("当前帧无法渲染").padding().background(.regularMaterial) }
            else { ProgressView() }
        }
        .frame(height:224).clipShape(RoundedRectangle(cornerRadius:14))
        .task(id:sample) {
            let key = sample
            frame = nil; failed = false
            do { try await Task.sleep(nanoseconds:90_000_000) } catch { return }
            let project = key.original ? vm.project : review.proposed
            let bytes = await painter.image(project,at:min(key.time,project.duration))
            guard !Task.isCancelled, key == sample else { return }
            frame = bytes.flatMap { UIImage(data:$0) }
            failed = frame == nil
        }
        HStack {
            Slider(value:$time,in:0...max(0.01,review.proposed.duration)).accessibilityLabel("素材预演时间")
            Text(String(format:"%.3f 秒",time)).font(.caption.monospacedDigit())
        }
    }
}

/// The Layers menu and both chat surfaces submit exactly the same typed
/// capability. Taking no action here cannot start a picker or a decode.
struct MovieCutSheet: View {
    @EnvironmentObject private var vm:AppModel
    @Environment(\.dismiss) private var dismiss
    let epoch:UUID
    let revision:Int
    let submit:(StudioMedia.Request)->Void
    @State private var slot = 0
    @State private var first = "0"
    @State private var last = "23"
    @State private var position = "0"
    @State private var speed = "100"
    @State private var backwards = false
    @State private var voice = false
    @State private var keepPitch = false
    @State private var warning = ""

    private var reels:[Layer] { StudioMovie.reels(in:vm.project) }
    private var current:Layer? { reels.indices.contains(slot-1) ? reels[slot-1] : nil }
    private var stale:Bool { vm.documentEpoch != epoch || vm.revision != revision }
    private var hasSound: Bool { slot == 0 ? voice : current?.stageLane?.playback?.window?.sound != nil }
    private var request:StudioMedia.Request? {
        guard let lo = Int(first), let hi = Int(last), let destination = Int(position),
              let rate = Int(speed), rate > 0 else { return nil }
        let mode:StudioMedia.Mode
        if slot == 0 { mode = !voice ? .movie : (keepPitch ? .moviePitch : .movieSound) }
        else { mode = !hasSound ? .videoCut : (keepPitch ? .videoPitch : .videoSync) }
        let edit = StudioMovie(mode:mode,slot:slot,first:lo,last:hi,destination:destination,
                               percent:backwards ? -rate : rate)
        return edit.valid ? StudioMedia.Request(movie:edit) : nil
    }
    private func field(_ title:String,_ text:Binding<String>,id:String) -> some View {
        HStack {
            Text(title)
            TextField(title,text:text).multilineTextAlignment(.trailing).keyboardType(.numberPad)
                .accessibilityIdentifier("movie."+id)
        }
    }
    private func refresh() {
        warning = ""
        let head = max(0,min(863_999,Int(exactly:(vm.currentTime*vm.project.frameRate+1e-8).rounded(.down)) ?? 0))
        position = String(head)
        first = "0"; last = "23"; speed = "100"; backwards = false
        keepPitch = current?.stageLane?.playback?.window?.pitchFrames != nil
        if let l = current, let m = l.mediaSamples {
            last = String(m.count-1)
            if let play = l.stageLane?.playback {
                if let cut = play.window {
                    first = String(cut.first); last = String(cut.last); backwards = cut.reverse
                }
                speed = String(Int((play.rate*100).rounded()))
            }
            if let span = l.stageLane?.span, let frame = Int(exactly:(span.start*vm.project.frameRate).rounded()) {
                position = String(frame)
            }
        }
    }
    var body:some View {
        NavigationStack {
            Form {
                Section("片源") {
                    Picker("操作",selection:$slot) {
                        Text("导入新电影").tag(0)
                        ForEach(reels.indices,id:\.self) { i in Text("重剪 \(i+1) · "+reels[i].name).tag(i+1) }
                    }.accessibilityIdentifier("movie.source")
                    if slot == 0 {
                        Toggle("提取原声到混音台",isOn:$voice).accessibilityIdentifier("movie.sound")
                        Text("源帧编号按工程 \(vm.project.frameClock.label) fps 计算，从 0 开始。可从长视频中选取任意连续 1–180 帧。").font(.footnote)
                    } else if let m = current?.mediaSamples {
                        Text("可用本地样本 0–\(m.count-1)，每张保持 \(m.hold) 帧。原片起点 \(m.originFrame ?? 0) @ \(m.frameClock.label) fps。")
                            .font(.footnote)
                    }
                    field("源入点",$first,id:"from")
                    field("源出点（含）",$last,id:"to")
                }
                Section("工程时间") {
                    field("放到第几帧",$position,id:"at")
                    field("速度百分比",$speed,id:"speed")
                    Toggle("倒放",isOn:$backwards).accessibilityIdentifier("movie.reverse")
                    if hasSound {
                        Toggle("保持原声音高",isOn:$keepPitch).accessibilityIdentifier("movie.pitch")
                        if keepPitch { Text("速度 50%–200%。保留原速采样，试听和混音时伸缩。倒放时原声也会反转。").font(.footnote) }
                    }
                }
                Section {
                    if let request { Text(verbatim:request.explanation).font(.footnote) }
                    else { Text((keepPitch && hasSound ? StudioMovie.Problem.pitch : .range).localizedDescription).font(.footnote) }
                    if stale { Text("工程已变化，请取消后重试。").foregroundStyle(.red) }
                    if !warning.isEmpty { Text(verbatim:warning).foregroundStyle(.red) }
                    Button("下一步 · 本机预演") {
                        guard let request, !stale else { return }
                        do { try request.preflight(in:vm.project); submit(request); dismiss() }
                        catch { warning = error.localizedDescription }
                    }
                    .disabled(request == nil || stale).accessibilityIdentifier("movie.prepare")
                }
            }
            .navigationTitle("电影片段").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } } }
            .onAppear { refresh() }
            .onChange(of:slot) { _,_ in refresh() }
        }
    }
}
