import AppKit

@main @MainActor struct Install {
    static func message(_ title:String,_ text:String,_ buttons:[String],warning:Bool=false) -> Int {
        let a=NSAlert()
        a.messageText=title;a.informativeText=text
        a.alertStyle=warning ? .warning:.informational
        for b in buttons {a.addButton(withTitle:b)}
        return a.runModal().rawValue-NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }
    static func invoke(_ exe:URL,_ option:String) -> (Bool,String) {
        let p=Process(),log=Pipe()
        p.executableURL=exe;p.arguments=[option]
        p.standardInput=FileHandle.nullDevice
        p.standardOutput=log;p.standardError=log
        do{
            try p.run()
            let data=try log.fileHandleForReading.readToEnd() ?? Data()
            p.waitUntilExit()
            return (p.terminationStatus==0,String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines))
        }catch{return (false,"无法运行安装组件，请重新解压完整的应用。")}
    }
    static func main(){
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.activate(ignoringOtherApps:true)
        let fm=FileManager.default
        let home=ProcessInfo.processInfo.environment["CODEX_HOME"].flatMap{$0.isEmpty ? nil:$0}
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex").path
        let helper=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Within Progress.app/Contents/Helpers/WithinService")
        let dir=URL(fileURLWithPath:home).appendingPathComponent("within-progress-share")
        let exists=fm.fileExists(atPath:dir.path)
        let option:String
        if exists{
            let (ok,status)=invoke(helper,"--check")
            if !ok{_ = message("保留当前安装",status,["好"],warning:true);return}
            let action=message("项目进度已安装","当前账户的 Codex 项目可直接使用。若要卸载，请先在悬浮窗设置中关闭登录自启，然后退出项目进度和 Codex。",["完成","卸载…"])
            guard action==1,message("要卸载项目进度吗？","移除应用和本安装器添加的设置。各项目的 PROGRESS.md 和其他配置将保留。",["取消","卸载"],warning:true)==1 else{return}
            option="--uninstall"
        }else{
            let info="为当前 Mac 账户的全部本机 Codex 项目添加进度侧栏、悬浮窗和便签更新规则。\n\n保存位置\n"+home+"\n\n已有配置会先备份。首次在项目里执行可写任务时检查便签，已有进度会保留。无需管理员权限。"
            guard message("安装项目进度",info,["安装","取消"])==0 else{return}
            option="--install"
        }
        let (ok,result)=invoke(helper,option)
        if !ok{_ = message("操作未完成",result,["好"],warning:true);return}
        if option=="--install"{
            _ = message("安装完成","重新打开 Codex，在本机项目开始一项可写任务，再发送“显示项目进度”。点击侧栏的“显示悬浮窗”打开主圈。需要自启时，在主圈设置中开启“登录时自动启动”。",["完成"])
        }else{_ = message("已卸载",result,["完成"])}
    }
}
