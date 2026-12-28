using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Threading;
using System.Windows.Forms;
namespace HomeNet {
public sealed partial class Panel {
    // The usual WireGuard port can be reserved by Hyper-V even without a listener.
    static int AvailablePort(){
        foreach(var port in new[]{51820,41194,42156}){
            try{
                using(var v4=new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp))
                using(var v6=new Socket(AddressFamily.InterNetworkV6, SocketType.Dgram, ProtocolType.Udp)){
                    v6.DualMode=false;
                    v4.ExclusiveAddressUse=true;
                    v6.ExclusiveAddressUse=true;
                    v4.Bind(new IPEndPoint(IPAddress.Any,port));
                    v6.Bind(new IPEndPoint(IPAddress.IPv6Any,port));
                    return port;
                }
            }catch(SocketException){ }
        }
        throw new IOException("Нет свободного порта WireGuard. Проверь резервирование UDP-портов в Windows.");
    }
    // All operations are run by the elevated menu only after a separate confirmation.
    static string Cmdlet(string command){
        return Run(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"),
            "-NoProfile -NonInteractive -Command \"[Console]::OutputEncoding=[Text.Encoding]::UTF8; $ErrorActionPreference='Stop'; "+command+"\"");
    }
    static string Sc(string command){
        return Run(Path.Combine(Environment.SystemDirectory,"sc.exe"),command);
    }
    static void CheckInstall(){
        if(!File.Exists(wg))throw new Exception("Сначала установи WireGuard.");
        if(Cmdlet("(Get-AuthenticodeSignature -LiteralPath ($env:ProgramFiles+'\\WireGuard\\wireguard.exe')).Status").Trim()!="Valid")
            throw new Exception("Не удалось подтвердить подпись WireGuard.");
    }
    static bool HasService(string name){
        var all=ServiceController.GetServices();
        try{return all.Any(s=>String.Equals(s.ServiceName,name,StringComparison.OrdinalIgnoreCase));}
        finally{foreach(var s in all)s.Dispose();}
    }
    static void PrivateFolder(string path){
        if(Directory.Exists(path))throw new Exception("Каталог уже существует. Проверь предыдущую установку.");
        var security=new DirectorySecurity();
        security.SetAccessRuleProtection(true,false);
        foreach(var sid in new[]{"S-1-5-18","S-1-5-32-544"})
            security.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(sid),FileSystemRights.FullControl,
            InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit,PropagationFlags.None,AccessControlType.Allow));
        Directory.CreateDirectory(path,security);
    }
    static void CopyClient(DirectoryInfo source,string dest){
        if((source.Attributes & FileAttributes.ReparsePoint)!=0)throw new IOException("Unexpected link");
        Directory.CreateDirectory(dest);
        foreach(var f in source.GetFiles()){
            if((f.Attributes&FileAttributes.ReparsePoint)!=0)throw new IOException("Unexpected link");
            f.CopyTo(Path.Combine(dest,f.Name),false);
        }
        foreach(var sub in source.GetDirectories())CopyClient(sub,Path.Combine(dest,sub.Name));
    }
    static string InstallDesktop(){
        CheckInstall();
        string dest=Path.GetDirectoryName(client);
        if(Directory.Exists(dest)||HasService("WireGuardTunnel$HomeNetClient"))throw new Exception("Существующая установка или совпадение имени туннеля.");
        var src=new DirectoryInfo(Path.Combine(root,"client"));
        if(!File.Exists(Path.Combine(src.FullName,"homenet_bridge.exe"))||!File.Exists(Path.Combine(src.FullName,"bridge-native.exe")))throw new Exception("Извлеки весь Windows-архив.");
        Directory.CreateDirectory(dest);
        PrivateFolder(Path.Combine(dest,"vault"));
        CopyClient(src,dest);
        return "Клиент установлен.";
    }
    static string AdapterName(string name){
        if(!System.Text.RegularExpressions.Regex.IsMatch(name,@"\A[\p{L}\d][\p{L}\d _().-]{0,100}\z"))throw new Exception("Недопустимое имя адаптера.");
        if(Cmdlet("(Get-NetAdapter -Physical -Name '"+name+"').Status").Trim()!="Up")throw new Exception("Выбери активный физический адаптер Ethernet или Wi-Fi.");
        return "'"+name+"'";
    }
    static bool CheckNat(){
        string previous=Cmdlet("Get-NetNat | Select-Object Name,InternalIPInterfaceAddressPrefix | ConvertTo-Csv -NoTypeInformation").Trim();
        if(previous.Length>0){
            string[] lines=previous.Split(new[]{'\n'},StringSplitOptions.RemoveEmptyEntries);
            if(lines.Length!=2||lines[1].Trim()!="\"HomeNetBridge\",\"10.71.0.0/24\"")throw new Exception("Уже есть другое правило NAT. Проверь настройки Hyper-V и контейнеров. Настройки не изменены.");
        }
        return previous.Length!=0;
    }
    static string ConfigureRouting(string name){
        string uplink=AdapterName(name);
        bool existing=CheckNat();
        Cmdlet("Get-NetIPInterface -InterfaceAlias 'HomeNet' -AddressFamily IPv4");
        if(!existing)Cmdlet("New-NetNat -Name HomeNetBridge -InternalIPInterfaceAddressPrefix '10.71.0.0/24'");
        Cmdlet("Set-NetIPInterface -InterfaceAlias 'HomeNet',"+uplink+" -AddressFamily IPv4 -Forwarding Enabled");
        return "Пересылка IPv4 и NAT настроены. Теперь можно показать QR для iPhone.";
    }
    static string SetupServer(bool update,string endpoint,string name){
        CheckInstall();
        string src=Path.Combine(root,"home-server.exe");
        string dir=Path.GetDirectoryName(server);
        if(!File.Exists(src))throw new Exception("Извлеки весь Windows-архив перед установкой.");
        if(!update){
            if(HasService("HomeNetBridge")||HasService("WireGuardTunnel$HomeNet"))throw new Exception("Имя службы занято. Проверь установленный сервер.");
            string alias=AdapterName(name);
            if(!System.Text.RegularExpressions.Regex.IsMatch(endpoint,@"\A[a-zA-Z0-9][a-zA-Z0-9.-]{0,252}\z"))throw new Exception("Неверный адрес");
            int port=AvailablePort();
            PrivateFolder(dir);
            File.Copy(src,server);
            File.WriteAllText(Path.Combine(dir,"config.json"),"{\"Host\":\""+endpoint+"\",\"Name\":\"HomeNet\",\"DNS\":\"1.1.1.1\",\"IPv6\":\"fd71:71:71::/64\",\"Bind\":\"127.0.0.1\",\"Port\":51821,\"UDP\":"+port+",\"Limit\":10}",new UTF8Encoding(false));
            Sc("create HomeNetBridge binPath= \"\\\""+server+"\\\" service\" start= auto DisplayName= \"HomeNet Bridge\"");
            Sc("failure HomeNetBridge reset= 86400 actions= restart/10000/restart/30000/restart/60000");
            Cmdlet("New-NetFirewallRule -DisplayName 'HomeNet Bridge "+port+"' -Group 'HomeNet Bridge' -Direction Inbound -Action Allow -Protocol UDP -LocalPort "+port+" -RemoteAddress LocalSubnet -Profile Any -InterfaceAlias "+alias);
        }
        using(var service=new ServiceController("HomeNetBridge")){
            if(update){
                if((File.GetAttributes(dir)&FileAttributes.ReparsePoint)!=0||(File.GetAttributes(server)&FileAttributes.ReparsePoint)!=0)throw new IOException("Unexpected link");
                if(service.Status!=ServiceControllerStatus.Stopped){
                    service.Stop();service.WaitForStatus(ServiceControllerStatus.Stopped,TimeSpan.FromSeconds(40));
                }
                File.Copy(src,server,true);
            }
            service.Start();service.WaitForStatus(ServiceControllerStatus.Running,TimeSpan.FromSeconds(35));
            for(int i=0;i<35;i++){
                Thread.Sleep(1000);service.Refresh();
                if(service.Status!=ServiceControllerStatus.Running)break;
                if(File.Exists(Path.Combine(dir,"admin.token"))){
                    try{Run(server,"devices");return "Сервер запущен. Для выхода в интернет через ПК нажми «Настроить интернет через ПК».";}
                    catch(Exception){if(i==34)throw;}
                }
            }
        }
        throw new Exception("Не удалось запустить сервер. Проверь "+Path.Combine(dir,"failure.log"));
    }
    async void Apply(Func<string> operation,bool launchClient=false){
        Enabled=false;log.Text="Выполняется…";
        try{log.Text=await System.Threading.Tasks.Task.Run(operation);if(launchClient)System.Diagnostics.Process.Start(client);}
        catch(Exception ex){log.Text=ex.Message;}
        finally{Enabled=true;UpdateState();}
    }
}
}
