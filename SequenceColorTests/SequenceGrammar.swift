import Foundation

extension SequenceChecks {
    /// Expected actions are assembled independently of the parser. Cover both
    /// compact chat and spaced commands; the backend runs once per format in
    /// CodecGrid, not for every equivalent spelling in this table.
    static func verifySequenceGrammar() {
        let leads = ["","请","帮我","请帮我"].flatMap { polite in
            ["导出","导出为","导出成","输出","存成","保存成","保存为","生成","export","render"].map { polite + $0 }
        }
        let profiles = [("Rec.709","srgb"),("P3","p3"),("Rec.2020","rec2020"),
                        ("非线性 sRGB","gamma"),("ACEScg","acescg")]
        let codecs = ["zip","zips","none","piz","pxr24","b44"]
        let orders = [[0,1,2],[0,2,1],[1,0,2],[1,2,0],[2,0,1],[2,1,0]]
        func expect(_ prompt:String, _ expected:ActionSpec) {
            guard let plan = StudioSequence.plan(prompt) else { fatalError("missed: " + prompt) }
            check(!plan.clearFirst && plan.actions == [expected] && StudioSequence.matches(expected,expected),prompt)
        }
        var exr = 0, png = 0
        for lead in leads {
            for joiner in [""," "] {
                for format in ["EXR","OpenEXR"] {
                    for (label,target) in profiles {
                        for codec in codecs {
                            for full in [false,true] {
                                var a = ActionSpec()
                                a.preset = "export"; a.shape = "exr"; a.target = target
                                a.hint = full ? "float32" : ""; a.switchTo = codec
                                a.text = "range"; a.from = 0; a.to = 12
                                let tokens = [label,codec.uppercased(),full ? "32位" : "16位"]
                                for order in orders {
                                    let command = [lead,format] + order.map { tokens[$0] } + ["范围0到12帧"]
                                    expect(command.joined(separator:joiner),a)
                                    exr += 1
                                }
                            }
                        }
                    }
                }
                for (label,target) in [("Display P3","p3"),("sRGB","srgb"),("不嵌入色彩配置","untagged")] {
                    for sixteen in [false,true] {
                        var a = ActionSpec()
                        a.preset = "export"; a.shape = "png"; a.target = target
                        a.hint = sixteen ? "png16" : ""
                        a.text = "range"; a.from = 0; a.to = 12
                        let depth = sixteen ? "16位" : "8位"
                        for tokens in [[label,depth],[depth,label]] {
                            expect(([lead,"PNG"] + tokens + ["范围0到12帧"]).joined(separator:joiner),a)
                            png += 1
                        }
                    }
                }
            }
        }
        check(exr == 57_600 && png == 960,"matrix must not silently shrink")

        // Keep the existing API token srgb (linear Rec.709) distinct from
        // explicit nonlinear sRGB. In compact form ZIP+sRGB starts with ZIPS.
        for (label,target) in [("sRGB","srgb"),("线性 sRGB","srgb"),("线性 Rec.709","srgb"),
                               ("linear Rec.709","srgb"),("linear Rec.2020","rec2020"),
                               ("线性 P3-D65","p3"),("P3-D65","p3"),("Display P3","p3"),
                               ("sRGB（非线性）","gamma"),("sRGB (非线性)","gamma"),
                               ("sRGB (gamma-encoded)","gamma"),("sRGB（gamma-encoded）","gamma"),
                               ("gamma-encoded sRGB","gamma"),("gamma sRGB","gamma"),("gamma","gamma")] {
            for codec in ["zip","zips"] {
                var a = ActionSpec()
                a.preset = "export"; a.shape = "exr"; a.target = target
                a.hint = "float32"; a.switchTo = codec
                expect("导出 EXR " + codec + " " + label + " 32-bit",a)
                expect("导出" + label + " OpenEXR " + codec + "压缩 32bit",a)
                var swapped = a; swapped.target = target == "gamma" ? "srgb" : "gamma"
                check(!StudioSequence.matches(swapped,a),"no transfer substitution: " + label)
            }
        }
        var bare = ActionSpec()
        bare.preset = "export"; bare.shape = "exr"; bare.switchTo = "zip"; bare.hint = "float32"
        for depth in ["32位","float32","32bit","32-bit","全浮点"] {
            expect("导出 EXR ZIP " + depth,bare)
        }
        bare.hint = ""
        for depth in ["16位","half","16bit","16-bit","半浮点"] {
            expect("导出 EXR ZIP " + depth,bare)
        }
        bare.hint = "float32"; bare.text = "rangeComps"; bare.target = "p3"
        bare.side = "backplate"; bare.from = 2; bare.to = 7
        expect("导出所有图层组合 EXR ZIP 32位 叠加浮点底片 P3 范围2至7帧",bare)
        for s in ["ZIP32","P ZIP 3","PSD ZIP 32位","ZIP 32位 PSD", "P3 ZIP 32位 ACEScg", "ZIP ZIPS 32位", "ZIP ZIP",
                  "ZIP 32位 16位","ZIP 32位 ../scene.exr","ZIP 32位 然后删除角色",
                  "ZIP 32位 范围9到2帧","ZIP 32位 范围0到65535帧","ZIP 32位 范围0到12帧 P3",
                  "非线性 sRGB 浮点底片", "gamma sRGB 线性底片","sRGB (gamma-encoded) backplate",
                  "线性 sRGB gamma","sRGB Rec.709","P3 ZIPS .png","ZIP 32bit 打开面板"] {
            check(StudioSequence.plan("导出 EXR " + s)?.actions.isEmpty == true,"unsafe EXR: " + s)
        }
        print("PASS O09/O10 parser: \(exr) EXR and \(png) PNG exact actions; 40 prefixes, compact/spaced, EXR/OpenEXR, all option orders, aliases and refusal checks.")
    }
}
