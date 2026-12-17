import Foundation

extension StudioChatTests {
    static let inkScripts: [(id:String,prompt:String,wire:String)] = [
        ("branchDraw","手绘路径 树冠 新建 平滑 开放 填色- 描边#FFC875 宽10 抽稀0 坐标 25,120 160,120 295,120；手绘路径 树冠 追加 平滑 开放 填色- 描边#15D7C5 宽8 抽稀0 坐标 160,104 160,70 160,20；手绘路径 树冠 追加 平滑 开放 填色- 描边#E66844 宽8 抽稀0 坐标 160,164 160,148 160,136",#"""
        {"actions":[
          {"preset":"vector_draw","target":"树冠","switchTo":"new","shape":"smoothOpen","color2":"#FFC875","size":10,"value":0,"text":"25,120 160,120 295,120"},
          {"preset":"vector_draw","target":"树冠","switchTo":"append","shape":"smoothOpen","color2":"#15D7C5","size":8,"value":0,"text":"160,104 160,70 160,20"},
          {"preset":"vector_draw","target":"树冠","switchTo":"append","shape":"smoothOpen","color2":"#E66844","size":8,"value":0,"text":"160,164 160,148 160,136"}
        ]}
        """#),
        ("branchLink","联动锚点 树冠 形状0 命令1 接 形状1 命令0 容差16；联动锚点 树冠 形状0 命令1 接 形状2 命令2 容差16",#"""
        [{"preset":"vector_junction","target":"树冠","from":0,"to":1,"x":1,"y":0,"value":16},
         {"preset":"vector_junction","target":"树冠","from":0,"to":1,"x":2,"y":2,"value":16}]
        """#),
        ("branchMove","精调节点 树冠 形状1 命令0 锚点 独立 到183,88 1秒",#"""
        [{"preset":"vector_move","target":"树冠","from":1,"to":0,"side":"anchor","hint":"free","x":183,"y":88,"shape":"key","moveX":1}]
        """#),
        ("branchHide","锚点显隐 树冠 形状0 命令1 隐藏",#"""
        [{"preset":"vector_visibility","target":"树冠","from":0,"to":1,"hint":"hide"}]
        """#),
        ("branchFree","解除锚点联动 树冠 形状2 命令2；锚点显隐 树冠 形状0 命令1 显示",#"""
        [{"preset":"vector_release","target":"树冠","from":2,"to":2},
         {"preset":"vector_visibility","target":"树冠","from":0,"to":1,"hint":"show"}]
        """#),
        ("branchSolo","精调节点 树冠 形状2 命令2 锚点 独立 到175,140 1秒",#"""
        [{"preset":"vector_move","target":"树冠","from":2,"to":2,"side":"anchor","hint":"free","x":175,"y":140,"shape":"key","moveX":1}]
        """#),
        ("inkRig","手绘路径 绸带 新建 折线 闭合 填色#FAAC5C 描边- 宽0 抽稀0 坐标 40,25 140,25 90,89；手绘路径 绸带 追加 折线 开放 填色- 描边#C64B26 宽6 抽稀0 坐标 30,130 102,130；手绘路径 绸带 追加 平滑 开放 填色- 描边#C64B26 宽6 抽稀0 坐标 108,130 155,146 210,130；手绘路径 花瓣 新建 平滑 闭合 填色#CF5435 描边- 宽0 抽稀0 坐标 28,58 88,12 139,28 164,87 88,102",#"""
        {"actions":[
          {"preset":"vector_draw","target":"绸带","switchTo":"new","shape":"lineClosed","color":"#FAAC5C","size":0,"value":0,"text":"40,25 140,25 90,89"},
          {"preset":"vector_draw","target":"绸带","switchTo":"append","shape":"lineOpen","color2":"#C64B26","size":6,"value":0,"text":"30,130 102,130"},
          {"preset":"vector_draw","target":"绸带","switchTo":"append","shape":"smoothOpen","color2":"#C64B26","size":6,"value":0,"text":"108,130 155,146 210,130"},
          {"preset":"vector_draw","target":"花瓣","switchTo":"new","shape":"smoothClosed","color":"#CF5435","size":0,"value":0,"text":"28,58 88,12 139,28 164,87 88,102"}
        ]}
        """#),
        ("inkMotion","精调节点 绸带 形状1 命令1 锚点 独立 到102,155 2秒；精调节点 绸带 形状2 命令0 锚点 独立 到108,155 2秒",#"""
        {"actions":[
          {"preset":"vector_move","target":"绸带","from":1,"to":1,"side":"anchor","hint":"free","x":102,"y":155,"shape":"key","moveX":2},
          {"preset":"vector_move","target":"绸带","from":2,"to":0,"side":"anchor","hint":"free","x":108,"y":155,"shape":"key","moveX":2}
        ]}
        """#),
        ("inkMorph","轮廓补间 绸带 形状0 参考 花瓣 形状0 自动 起点0 1秒",#"""
        [{"preset":"vector_morph","target":"绸带","from":0,"switchTo":"花瓣","to":0,"hint":"auto","value":0,"shape":"key","moveX":1}]
        """#),
        ("inkWeld","焊接笔画 绸带 形状1 尾接头 形状2 容差8",#"""
        [{"preset":"vector_weld","target":"绸带","from":1,"to":2,"hint":"endStart","value":8}]
        """#),
        ("inkKnot","精调节点 绸带 形状1 命令1 锚点 独立 到95,100 1秒",#"""
        [{"preset":"vector_move","target":"绸带","from":1,"to":1,"side":"anchor","hint":"free","x":95,"y":100,"shape":"key","moveX":1}]
        """#),
        ("inkDraw","手绘路径 墨迹 新建 平滑 闭合 填色#9DDCCD 描边#23465A 宽3 抽稀0 坐标 45,96 100,40 176,90 104,135；手绘路径 墨迹 追加 折线 开放 填色- 描边#B34829 宽4 抽稀1 坐标 70,92 101,81 130,95",#"""
        {"actions":[
          {"preset":"vector_draw","target":"墨迹","switchTo":"new","shape":"smoothClosed","color":"#9DDCCD","color2":"#23465A","size":3,"value":0,"text":"45,96 100,40 176,90 104,135"},
          {"preset":"vector_draw","target":"墨迹","switchTo":"append","shape":"lineOpen","color2":"#B34829","size":4,"value":1,"text":"70,92 101,81 130,95"}
        ]}
        """#),
        ("inkEdit","细分线段 墨迹 形状0 命令3 比例0.5；删除锚点 墨迹 形状0 命令3；精调节点 墨迹 形状0 命令1 入柄 镜像 到78,37 基准；节点曲率 墨迹 形状0 命令2 强度0.85 基准",#"""
        {"actions":[
          {"preset":"vector_split","target":"墨迹","from":0,"to":3,"value":0.5},
          {"preset":"vector_delete","target":"墨迹","from":0,"to":3},
          {"preset":"vector_move","target":"墨迹","from":0,"to":1,"side":"controlIn","hint":"mirrored","x":78,"y":37,"shape":"base","moveX":0},
          {"preset":"vector_curve","target":"墨迹","from":0,"to":2,"value":0.85,"shape":"base","moveX":0}
        ]}
        """#),
        ("inkKey","节点曲率 墨迹 形状0 命令2 强度0 1秒；连续磁笔 墨迹 形状0 推动 平滑 半径35 强度1 1秒 坐标 100,40 100,64",#"""
        {"actions":[
          {"preset":"vector_curve","target":"墨迹","from":0,"to":2,"value":0,"shape":"key","moveX":1},
          {"preset":"vector_magnet","target":"墨迹","from":0,"hint":"push","side":"smooth","size":35,"value":1,"shape":"key","moveX":1,"text":"100,40 100,64"}
        ]}
        """#),
        ("inkSelectedPush","选点磁笔 墨迹 形状0 锚点0,2 推动 等强 半径500 强度1 1秒 坐标 45,96 61,112",#"""
        [{"preset":"vector_magnet","target":"墨迹","from":0,"hint":"pushSelected","switchTo":"0,2","side":"constant","size":500,"value":1,"shape":"key","moveX":1,"text":"45,96 61,112"}]
        """#),
        ("inkSelectedRestore","选点磁笔 墨迹 形状0 锚点2 恢复 等强 半径500 强度0.5 1秒 坐标 45,96 61,112",#"""
        [{"preset":"vector_magnet","target":"墨迹","from":0,"hint":"restoreSelected","switchTo":"2","side":"constant","size":500,"value":0.5,"shape":"key","moveX":1,"text":"45,96 61,112"}]
        """#),
        ("inkRestore","连续磁笔 墨迹 形状0 恢复 圆形 半径32 强度1 2秒 坐标 40,64 160,64",#"""
        {"actions":[
          {"preset":"vector_magnet","target":"墨迹","from":0,"hint":"restore","side":"circular","size":32,"value":1,"shape":"key","moveX":2,"text":"40,64 160,64"}
        ]}
        """#)
    ]
}
