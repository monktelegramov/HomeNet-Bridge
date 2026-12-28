using System;
using System.IO;
using System.Diagnostics;
using System.Drawing;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace HomeNet {
public sealed partial class Panel : Form {
    static readonly string root = AppDomain.CurrentDomain.BaseDirectory;
    static readonly string pf = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
    static readonly string server = Path.Combine(pf, @"HomeNetBridgeServer\home-server.exe");
    static readonly string client = Path.Combine(pf, @"HomeNetBridgeClient\homenet_bridge.exe");
    static readonly string wg = Path.Combine(pf, @"WireGuard\wireguard.exe");
    static readonly Color bg = Color.FromArgb(8,14,25), ink = Color.FromArgb(230,239,250),
        dim = Color.FromArgb(166,186,211), mint = Color.FromArgb(100,245,204), blue = Color.FromArgb(26,42,63);
    readonly bool admin = new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator);
    readonly TextBox host = new TextBox(), log = new TextBox();
    readonly ComboBox card = new ComboBox();
    readonly NumericUpDown id = new NumericUpDown();
    readonly List<string> addresses = new List<string>();
    readonly Label state = new Label();
    Button setup, qr, route, devices, revoke, desktop;
    bool installed {get{return File.Exists(server);}}
    [DllImport("user32.dll")] static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint affinity);

    [STAThread] public static void Main(string[] args){
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        var window=new Panel();
        if(args.Length==1 && args[0]=="--phone")window.Shown+=(s,e)=>window.BeginInvoke(new Action(window.Wizard));
        Application.Run(window);
    }
    void Put(Control c,int x,int y,int w,int h){
        c.SetBounds(x,y,w,h);Controls.Add(c);
    }
    void LabelAt(string text,int x,int y,int width,int size,Color color){
        Label l=new Label{Text=text,ForeColor=color,Font=new Font("Segoe UI",size, size>=13?FontStyle.Bold:FontStyle.Regular)};
        Put(l,x,y,width,size*2+9);
    }
    Button Add(string text,int x,int y,int width,Action run,bool primary=false){
        var b=new Button{Text=text,FlatStyle=FlatStyle.Flat,BackColor=primary?mint:blue,ForeColor=primary?bg:ink,Cursor=Cursors.Hand};
        b.FlatAppearance.BorderSize=0;
        b.Click+=(o,e)=>{try{run();}catch(Exception ex){log.Text=ex.Message;}};
        Put(b,x,y,width,40);return b;
    }
    public Panel(){
        Text="HomeNet Bridge   /   Windows + iPhone";
        Font=new Font("Segoe UI",10);BackColor=bg;ForeColor=ink;
        AutoScaleMode=AutoScaleMode.Dpi;AutoScaleDimensions=new SizeF(96,96);
        FormBorderStyle=FormBorderStyle.FixedSingle;MaximizeBox=false;
        StartPosition=FormStartPosition.CenterScreen;ClientSize=new Size(714,672);
        LabelAt("HomeNet Bridge",24,15,382,22,mint);
        Add(HasService("HomeNetBridge")?"Проверить подключение":"Настроить iPhone",428,18,262,Wizard,true);
        state.ForeColor=dim;Put(state,26,67,662,32);
        LabelAt("1   Домашний компьютер",24,103,380,14,ink);
        Add("Скачать WireGuard",476,99,214,()=>Process.Start("https://www.wireguard.com/install/"));
        LabelAt("Физический адаптер",26,146,265,10,dim);
        LabelAt("Адрес ПК для iPhone (IPv4 или DNS)",316,146,370,10,dim);
        card.DropDownStyle=ComboBoxStyle.DropDownList;Put(card,26,173,270,30);Put(host,316,173,374,30);
        foreach(var nic in NetworkInterface.GetAllNetworkInterfaces()){
            if(nic.OperationalStatus!=OperationalStatus.Up||nic.NetworkInterfaceType==NetworkInterfaceType.Loopback||nic.NetworkInterfaceType==NetworkInterfaceType.Tunnel)continue;
            var properties=nic.GetIPProperties();
            if(properties.GatewayAddresses.Count==0)continue;
            foreach(var ip in properties.UnicastAddresses){
                if(ip.Address.AddressFamily!=AddressFamily.InterNetwork)continue;
                card.Items.Add(nic.Name);addresses.Add(ip.Address.ToString());break;
            }
        }
        card.SelectedIndexChanged+=(o,e)=>{if(card.SelectedIndex>=0)host.Text=addresses[card.SelectedIndex];};
        if(card.Items.Count>0)card.SelectedIndex=card.Items.Contains("Ethernet")?card.Items.IndexOf("Ethernet"):0;
        LabelAt("Мастер работает внутри домашней сети. Для доступа извне понадобится отдельная настройка.",26,211,670,9,dim);
        setup=Add("Установить сервер",26,244,320,()=>Install(false),true);
        route=Add("Настроить интернет через ПК",364,244,326,EnableRouting);
        LabelAt("2   Подключение iPhone",24,308,470,14,ink);
        LabelAt("В приложении WireGuard на телефоне нажми «+» → «Сканировать QR-код».",26,348,664,10,dim);
        qr=Add("Показать QR для iPhone",26,384,320,ShowQr,true);
        devices=Add("Список устройств",364,384,326,ShowDevices);
        log.ReadOnly=true;log.Multiline=true;log.ScrollBars=ScrollBars.Vertical;log.BackColor=blue;log.ForeColor=ink;log.BorderStyle=BorderStyle.FixedSingle;
        Put(log,26,438,664,91);
        LabelAt("ID устройства",26,550,112,10,dim);
        id.Minimum=1;id.Maximum=int.MaxValue;Put(id,145,546,104,30);
        revoke=Add("Отозвать доступ",264,539,210,Revoke);
        Add("Инструкция",488,539,202,()=>Process.Start("https://github.com/monktelegramov/HomeNet-Bridge/blob/main/README.ru.md"));
        desktop=Add("Клиент для второго ПК",26,608,312,()=>Install(true));
        LabelAt("Для связки ПК + iPhone клиент Windows не нужен.",351,619,351,9,dim);
        log.Text=admin?"Убедись, что выбран домашний адаптер. При наличии другого VPN проверь, куда он направляет трафик.":"Кнопка справа вверху открывает мастер или список устройств. Для ручной настройки запусти HomeNet.exe от администратора.";
        UpdateState();
        Activated+=(o,e)=>UpdateState();
    }
    void UpdateState(){
        bool ready=File.Exists(wg);
        state.Text="WireGuard  "+(ready?"установлен":"не найден")+"       /       Сервер  "+(!admin?"требуются права":installed?"установлен":"не установлен");
        setup.Text=admin&&installed?"Обновить сервер":"Установить сервер";
        setup.Enabled=admin&&ready;route.Enabled=qr.Enabled=devices.Enabled=revoke.Enabled=admin&&ready&&installed;
        desktop.Enabled=ready;
        host.Enabled=!installed;
    }
    void Elevate(string args){
        Process.Start(new ProcessStartInfo(Application.ExecutablePath,args){UseShellExecute=true,Verb="runas",WorkingDirectory=root});Close();
    }
    async void Wizard(){
        try {
            if(!File.Exists(wg))throw new Exception("Сначала установи официальный WireGuard для Windows.");
            if(!admin){Elevate("--phone");return;}
            if(installed){ShowDevices();return;}
            string a=Adapter();
            string addr=addresses[card.SelectedIndex];
            if(!Ask("Настроить этот ПК для iPhone по домашнему Wi-Fi?\n\n"+a+"  •  "+addr+"\n\nБудет установлена служба HomeNetBridge, разрешён один UDP-порт из локальной подсети, включены пересылка IPv4 и NAT для 10.71.0.0/24. После этого появится QR с приватным ключом. Не пересылай его.\n\nДля продолжения нажми «Да»."))return;
            Enabled=false;log.Text="Устанавливаю службу. Это может занять около минуты…";
            await Task.Run(()=>{CheckNat();SetupServer(false,addr,a);});
            log.Text="Настраиваю IPv4 и NAT…";
            await Task.Run(()=>ConfigureRouting(a));
            Enabled=true;UpdateState();
            ShowQr(true);
        }catch(Exception ex){if(!IsDisposed){Enabled=true;UpdateState();log.Text=ex.Message;}}
    }
    bool Ask(string text){
        return MessageBox.Show(this,text,"HomeNet Bridge",MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2)==DialogResult.Yes;
    }
    string Adapter(){
        string n=card.Text;
        if(!Regex.IsMatch(n,@"^[\p{L}\d][\p{L}\d _().-]{0,100}$"))throw new Exception("Выбери физический адаптер с доступом в интернет.");
        return n;
    }
    static string Run(string exe,string args){
        var info=new ProcessStartInfo(exe,args){StandardOutputEncoding=Encoding.UTF8,UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=root,RedirectStandardOutput=true,RedirectStandardError=true,StandardErrorEncoding=Encoding.UTF8};
        if(Path.GetFileName(exe).Equals("powershell.exe",StringComparison.OrdinalIgnoreCase)){
            info.EnvironmentVariables["PSModulePath"]=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\Modules");
            info.WorkingDirectory=Environment.SystemDirectory;
        }
        using(var p=Process.Start(info)){
            var error=p.StandardError.ReadToEndAsync();
            var output=p.StandardOutput.ReadToEndAsync();
            if(!p.WaitForExit(110000)){p.Kill();throw new Exception("Время ожидания истекло. Проверь состояние службы.");}
            string result=output.Result;
            if(p.ExitCode!=0)throw new Exception(error.Result+"\r\n"+result);
            return result;
        }
    }
    async void Execute(string exe,string args,bool open=false){
        Enabled=false;log.Text="Выполняется…";
        try{string result=await Task.Run(()=>Run(exe,args));log.Text=String.IsNullOrWhiteSpace(result)?"Готово":result;if(open)Process.Start(client);}
        catch(Exception ex){log.Text=ex.Message;}
        finally{Enabled=true;UpdateState();}
    }
    void Install(bool pc){
        if(!admin){Elevate("");return;}
        if(pc&&File.Exists(client)){Process.Start(client);return;}
        if(pc){if(Ask("Установить клиент для второго компьютера? Для подключения iPhone это не требуется."))Apply(InstallDesktop,true);return;}
        if(installed){if(Ask("Обновить службу с сохранением настроек? Активные подключения прервутся."))Apply(()=>SetupServer(true,null,null));return;}
        string addr=host.Text.Trim();
        if(!Regex.IsMatch(addr,@"\A[a-zA-Z0-9][a-zA-Z0-9.-]{0,252}\z")||Uri.CheckHostName(addr)==UriHostNameType.Unknown)throw new Exception("Введи IPv4 или доменное имя без порта.");
        string a=Adapter();
        if(Ask("Установить службу HomeNetBridge и открыть один входящий UDP-порт из локальной подсети на адаптере "+a+"? Используй только доверенную домашнюю сеть.\n\nАдрес подключения для телефона: "+addr+". Внешний доступ к регистрации будет отключён."))
            Apply(()=>SetupServer(false,addr,a));
    }
    void EnableRouting(){
        string a=Adapter();
        if(Ask("Включить пересылку IPv4 между HomeNet и "+a+" и создать WinNAT для 10.71.0.0/24? Не продолжай при конфликте подсетей."))Apply(()=>ConfigureRouting(a));
    }
    void Revoke(){
        if(Ask("Отозвать ключ устройства с ID "+id.Value+"? Для повторного входа потребуется новый QR."))Execute(server,"revoke "+id.Value);
    }
    void ShowDevices(){Execute(server,"devices");}
    static byte[] ReadQR(){
        var info=new ProcessStartInfo(server,"wireguard-qr"){UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true,StandardErrorEncoding=Encoding.UTF8};
        using(var p=Process.Start(info))using(var stream=new MemoryStream()){
            var error=p.StandardError.ReadToEndAsync();
            var copy=p.StandardOutput.BaseStream.CopyToAsync(stream);
            if(!p.WaitForExit(18000)){p.Kill();throw new Exception("Сервер не отвечает.");}
            copy.Wait();
            if(p.ExitCode!=0)throw new Exception("Проверь службу, лимит устройств и версию сервера. "+error.Result);
            var result=stream.ToArray();Array.Clear(stream.GetBuffer(),0,(int)stream.Length);return result;
        }
    }
    void ShowQr(){ShowQr(false);}
    async void ShowQr(bool confirmed){
        if(!confirmed&&!Ask("Создать новый ключ iPhone и сразу выдать доступ к домашней сети?\n\nQR содержит приватный ключ. Не фотографируй и не пересылай его. Окно закроется через 2 минуты, но ключ действует до отзыва."))return;
        Enabled=false;log.Text="Создаю профиль…";
        byte[] raw=null;
        try{
            raw=await Task.Run(()=>ReadQR());
            using(var data=new MemoryStream(raw))
            using(var image=Image.FromStream(data))
            using(var popup=new Form())
            using(var timer=new Timer()){
                popup.Text="WireGuard  •  Сканируй только своим iPhone  •  Не делись кодом";
                int size=Math.Min(640,Screen.FromControl(this).WorkingArea.Height-95);
                popup.ClientSize=new Size(size,size);popup.StartPosition=FormStartPosition.CenterParent;popup.FormBorderStyle=FormBorderStyle.FixedDialog;
                popup.MaximizeBox=false;popup.MinimizeBox=false;popup.BackColor=Color.White;
                popup.Controls.Add(new PictureBox{Dock=DockStyle.Fill,Image=image,SizeMode=PictureBoxSizeMode.Zoom});
                popup.Shown+=(s,e)=>{SetWindowDisplayAffinity(popup.Handle,0x11);};
                timer.Interval=120000;timer.Tick+=(s,e)=>popup.Close();timer.Start();Enabled=true;popup.ShowDialog(this);
            }
            log.Text="Профиль создан. Включи туннель WireGuard на телефоне и проверь последнее рукопожатие в списке устройств. Если код не отсканирован, отзови неиспользуемый ID.";
        }catch(Exception ex){log.Text=ex.Message+" Проверь список устройств перед повтором.";}
        finally{if(raw!=null)Array.Clear(raw,0,raw.Length);Enabled=true;UpdateState();}
    }
}
}
