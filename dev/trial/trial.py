"""Only for a throw-away GitHub machine. Never merged."""
import json, os, subprocess, sys, time, traceback, ctypes
from ctypes import wintypes as w
import psutil
from PIL import ImageGrab
import shots
from shots import App, user32

assert os.environ.get("GITHUB_ACTIONS") == "true"
OUT = r"C:\out"; os.makedirs(OUT, exist_ok=True)
ROAM, LOCAL = os.environ["APPDATA"], os.environ["LOCALAPPDATA"]
SUPPORT = os.path.join(ROAM, "Gigaion, LLC", "Airclone")
ODD = r"C:\Work\Plans [2026] and more"
ENV = {k: v for k, v in os.environ.items() if not k.upper().startswith(("GITHUB_", "RUNNER_", "RCLONE"))}

def ps(cmd):
    r = subprocess.run(["powershell", "-NoProfile", "-Command", cmd], capture_output=True, text=True)
    return (r.stdout + r.stderr).strip()

def screen(name): ImageGrab.grab().save(os.path.join(OUT, name + ".png"))
def running(): return [p for p in psutil.process_iter(["name", "exe", "pid"]) if (p.info["name"] or "").lower() == "airclone.exe"]

class Any(App):
    """An App that is started by [how] and then looked for by its name."""
    def __init__(self, name, how):
        self.steps, self.count, self.window = os.path.join(OUT, name), 0, 0
        os.makedirs(self.steps, exist_ok=True)
        subprocess.Popen(how, env=ENV)
        for _ in range(300):
            for p in running():
                self.process = p
                self.window = self._find()
                if self.window: break
            if self.window: break
            time.sleep(.2)
        if not self.window: screen(name + "-no-window"); raise SystemExit("no window")
        print("started", self.process.exe())
        self.away(); time.sleep(5); self.place(); self.still(1); self.nudge(); self.still(2, 40); self.step("open")
    def do(self, name, wait=1.0):
        self.away(); time.sleep(wait); self.still(1, 15); self.step(name)
    def palette(self, words, name):
        self.command(words); self.do(name)

def seed(more=None, clean=False):
    f = os.path.join(SUPPORT, "shared_preferences.json")
    os.makedirs(SUPPORT, exist_ok=True)
    if clean:
        if os.path.exists(f): os.remove(f)
        return
    p = {"layout_desktop": "explorer", "themeMode": "light", "look_intro_seen": 1000000, "interface_scale": 1.0, **(more or {})}
    json.dump({"flutter." + k: v for k, v in p.items()}, open(f, "w", encoding="utf-8"))

def task(id): return {"transfer_tasks": json.dumps([{
    "id": id, "name": "Nightly letters", "srcFs": r"C:\Work\Letters", "srcLabel": "Letters", "dstFs": r"C:\Work\Copy",
    "dstLabel": "Copy", "options": {"mode": "copy"}, "schedule": {"kind": "daily", "intervalMinutes": 360, "hour": 3, "minute": 0, "weekdays": []},
    "lastRun": "2099-01-01T00:00:00", "runWhileClosed": True}])}

def tasks(): return ps(r"Get-ScheduledTask | ? { $_.TaskPath -like '*Airclone*' } | % { $_.TaskPath + $_.TaskName + ' -> ' + $_.Actions[0].Execute + ' ' + $_.Actions[0].Arguments + ' end=' + $_.Triggers[0].EndBoundary }; $s=New-Object -ComObject Schedule.Service; $s.Connect(); $s.GetFolder('\').GetFolders(0) | % { 'folder ' + $_.Path }")

def left(title):
    print(f"--- what is there: {title}")
    print("tasks:\n" + tasks())
    print("processes:", [(p.info["name"], p.info["exe"]) for p in psutil.process_iter(["name", "exe"]) if p.info["name"].lower() in ("airclone.exe", "rclone.exe")])
    print("package:", ps("(Get-AppxPackage *irclone*).PackageFullName"))
    print(ps(r"Get-ChildItem $env:LOCALAPPDATA\Packages -Filter *irclone* | % FullName; "
      r"'C:\Program Files\Airclone',($env:LOCALAPPDATA+'\Programs\Airclone'),($env:APPDATA+'\Gigaion, LLC'),($env:LOCALAPPDATA+'\Gigaion, LLC'),($env:APPDATA+'\rclone') | ? { Test-Path -LiteralPath $_ } | % { Get-ChildItem -LiteralPath $_ -Recurse | Select -First 25 | % FullName }; "
      r"Get-ChildItem $env:TEMP -Filter *irclone* | % FullName; "
      r"Get-ChildItem ($env:APPDATA+'\Microsoft\Windows\Start Menu'),($env:ProgramData+'\Microsoft\Windows\Start Menu'),$env:USERPROFILE\Desktop -Recurse -Filter *irclone* | % FullName; "
      r"foreach ($r in 'HKCU:\Software','HKCU:\Software\Classes','HKCU:\Software\Microsoft\Windows\CurrentVersion\Run','HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\Software') { Get-ChildItem $r -EA 0 | ? { $_.Name -match 'irclone|Gigaion' -or $_.GetValue('DisplayName') -match 'irclone' } | % Name; (Get-Item $r -EA 0).Property | ? { $_ -match 'irclone' } }"))

def hide(pw, key):
    data = (key + pw).encode()
    raw = bytes([0xFF, 0, len(data), 3]) + b"abc" + data
    return "".join(f"{(~b & 0xFF) ^ 0xA3:02X}" for b in raw)

def prepare():
    for d in ("Letters", "Copy", "Recipes", os.path.basename(ODD)): os.makedirs(os.path.join(r"C:\Work", d), exist_ok=True)
    open(r"C:\Work\Letters\hello.txt", "w").write("hello")
    for n in ("a=1, b=2.txt", "other.txt"): open(os.path.join(ODD, n), "w").write("x")
    os.makedirs(r"C:\Share\Photos", exist_ok=True); open(r"C:\Share\list.txt", "w").write("x")
    fz = os.path.join(ROAM, "FileZilla"); os.makedirs(fz, exist_ok=True)
    open(os.path.join(fz, "sitemanager.xml"), "w", encoding="utf-8").write('''<?xml version="1.0" encoding="UTF-8"?>
<FileZilla3 version="3.68.1" platform="windows"><Servers><Folder expanded="1">Office&#xA;
<Server><Host>127.0.0.1</Host><Port>8022</Port><Protocol>1</Protocol><Type>0</Type><User>sample</User><Pass encoding="base64">c2FtcGxl</Pass><Logontype>1</Logontype><Name>Print shop</Name><RemoteDir></RemoteDir></Server></Folder>
<Server><Host>ftp.example.com</Host><Port>21</Port><Protocol>0</Protocol><Type>0</Type><User>anna</User><Pass encoding="crypt" pubkey="x">abcd</Pass><Logontype>1</Logontype><Name>Old website</Name></Server></Servers></FileZilla3>''')
    open(os.path.join(ROAM, "WinSCP.ini"), "w", encoding="utf-8").write(
        "[Sessions\\Default%20Settings]\nHostName=\n\n[Sessions\\Garden/Weather%20station]\nHostName=127.0.0.1\nPortNumber=8022\nUserName=sample\nFSProtocol=2\nPassword="
        + hide("sample", "sample127.0.0.1") + "\n\n[Sessions\\Shop%20files]\nHostName=dav.example.com\nPortNumber=443\nUserName=lee\nFSProtocol=6\nFtps=1\n")
    cd = os.path.join(ROAM, "Cyberduck", "Bookmarks"); os.makedirs(cd, exist_ok=True)
    open(os.path.join(cd, "a1.duck"), "w", encoding="utf-8").write('''<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Protocol</key><string>sftp</string><key>Nickname</key><string>Studio box</string><key>Hostname</key><string>files.example.com</string><key>Port</key><string>22</string><key>Username</key><string>kim</string></dict></plist>''')
    print(ps(r"$s=New-Object -ComObject Shell.Application; $s.Namespace('C:\Work\Recipes').Self.InvokeVerb('pintohome'); Start-Sleep 3; $s.Namespace('shell:::{679f85cb-0220-4080-b29b-5540cc05aab6}').Items() | % { 'explorer has ' + $_.Path }"))
    subprocess.Popen([r"C:\Portable\rclone.exe", "--config", "NUL", "serve", "sftp", r"C:\Share", "--addr", "127.0.0.1:8022", "--user", "sample", "--pass", "sample"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

def consoles(): return {p.pid: p for p in psutil.process_iter(["name"]) if p.info["name"].lower() in ("cmd.exe", "powershell.exe", "windowsterminal.exe", "wt.exe")}

def native(app, tag):
    """Terminal and Explorer, from this copy."""
    for folder, name in ((ODD, "odd"), (r"C:\Work\Letters", "plain")):
        app.go(folder); app.do("folder-" + name)
        before = consoles()
        app.command("Open in Terminal"); time.sleep(5)
        for pid, p in consoles().items():
            if pid not in before:
                try: print(f"{tag} terminal in {name}: {p.name()} cwd={p.cwd()}")
                except Exception as e: print(tag, "terminal", p, e)
                screen(f"{tag}-terminal-{name}")
        for pid, p in consoles().items():
            if pid not in before:
                try: p.kill()
                except Exception: pass
        app.place()
    app.go(ODD); app.do("odd-again"); app.type("a="); app.do("selected")
    app.command("Show in File Explorer"); time.sleep(6)
    print(f"{tag} explorer:", ps("(New-Object -ComObject Shell.Application).Windows() | % { $_.Document.Folder.Self.Path + ' selected: ' + (($_.Document.SelectedItems() | % Name) -join '|') }"))
    screen(tag + "-explorer")
    ps("(New-Object -ComObject Shell.Application).Windows() | % { $_.Quit() }"); app.place()

def msix():
    print(ps(r"Add-AppxPackage C:\dl\airclone.msix; Get-AppxPackage *irclone* | fl Name,PackageFamilyName,Version,Status"))
    fam = ps("(Get-AppxPackage *irclone*).PackageFamilyName"); appid = ps("(Get-AppxPackage *irclone* | Get-AppxPackageManifest).Package.Applications.Application.Id")
    how = ["explorer.exe", rf"shell:AppsFolder\{fam}!{appid}"]
    seed(clean=True)
    a = Any("msix-first", how); a.close()
    print("tasks before", tasks())
    seed(task("trial-store"))
    a = Any("msix", how)
    print("tasks with the package:\n" + tasks())
    native(a, "msix")
    a.palette("Import remotes", "import")
    left("package installed, app open")
    a.close()
    print("run by the scheduler:", ps(r"$t=Get-ScheduledTask | ? TaskPath -like '*Airclone*'; $t | Start-ScheduledTask; Start-Sleep 25; $t | Get-ScheduledTaskInfo | % LastTaskResult; Get-ChildItem C:\Work\Copy | % Name"))
    print(ps("Get-AppxPackage *irclone* | Remove-AppxPackage")); time.sleep(5)
    left("package removed")

def setup():
    r = subprocess.run([r"C:\dl\airclone-setup-x64.exe", "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART"]); print("setup exit", r.returncode)
    exe = ps(r"'C:\Program Files\Airclone\airclone.exe',($env:LOCALAPPDATA+'\Programs\Airclone\airclone.exe') | ? { Test-Path $_ }")
    seed(task("trial-setup"))
    a = Any("setup", [exe]); print("tasks with setup:\n" + tasks())
    native(a, "setup")
    left("installed, app open")
    r = subprocess.run([os.path.join(os.path.dirname(exe), "unins000.exe"), "/VERYSILENT", "/SUPPRESSMSGBOXES"]); print("uninstall exit", r.returncode); time.sleep(4)
    left("uninstalled with the app open")

print("windows terminal:", ps("(Get-AppxPackage *WindowsTerminal*).PackageFullName; (Get-Command wt.exe -EA 0).Source; [Environment]::OSVersion.Version.ToString()"))
print(ps("Get-AppxPackage *WindowsTerminal* | Remove-AppxPackage"))
def explorer_forms():
    pairs = [(r"C:\Work\Doe, Jane", "plain.txt"), (r"C:\Work", "a,b.txt"), (r"C:\Work", "c=d.txt"), (r"C:\Work", "e, f=g h.txt"), (r"C:\Work", "normal name.txt")]
    look = "(New-Object -ComObject Shell.Application).Windows() | % { $_.Document.Folder.Self.Path + ' | ' + (($_.Document.SelectedItems() | % Name) -join '|'); $_.Quit() }"
    for d, n in pairs:
        os.makedirs(d, exist_ok=True); p = os.path.join(d, n); open(p, "w").write("x")
        sp = " " in p
        forms = {
            "now": subprocess.list2cmdline(["explorer.exe", '/select,"%s"' % p]),
            "one argument": 'explorer.exe "/select,%s"' % p if sp else "explorer.exe /select,%s" % p,
            "two arguments": 'explorer.exe /select, "%s"' % p if sp else "explorer.exe /select, %s" % p,
            "raw quotes": 'explorer.exe /select,"%s"' % p,
        }
        for k, line in forms.items():
            subprocess.Popen(line); time.sleep(4)
            print("FORM", k, "|", p, "->", ps(look))
        dll = ctypes.WinDLL("shell32"); ole = ctypes.WinDLL("ole32"); ole.CoInitialize(None)
        dll.ILCreateFromPathW.restype = ctypes.c_void_p
        pid = dll.ILCreateFromPathW(ctypes.c_wchar_p(p)); hr = dll.SHOpenFolderAndSelectItems(ctypes.c_void_p(pid), 0, None, 0); time.sleep(4)
        print("FORM api", hr, "|", p, "->", ps(look))

def walk():
    """Step D2, in the real package, as a new user."""
    print(ps(r"Add-AppxPackage C:\dl\airclone.msix"))
    fam = ps("(Get-AppxPackage *irclone*).PackageFamilyName"); appid = ps("(Get-AppxPackage *irclone* | Get-AppxPackageManifest).Package.Applications.Application.Id")
    seed(clean=True); import shutil; shutil.rmtree(SUPPORT, ignore_errors=True)
    down = os.path.join(os.environ["USERPROFILE"], "Downloads"); open(os.path.join(down, "ticket.txt"), "w").write("x")
    a = Any("walk", ["explorer.exe", rf"shell:AppsFolder\{fam}!{appid}"])
    a.click(1143, 667); a.do("look-used")
    a.click(100, 287); a.do("downloads")
    a.click(304, 24); a.do("split")
    a.click(100, 255); a.do("documents-other-side")
    a.drag(350, 215, 1300, 500); a.do("dragged", 3)
    a.click(1347, 114); a.do("transfers"); a.key("esc")
    a.click(304, 24); a.do("split-again")
    a.wheel(100, 600, 20); a.do("side-bottom")
    a.click(60, 114); a.do("new-menu"); a.key("esc")
    a.palette("Add a remote", "add-remote"); a.type("local"); a.do("local-typed")
    a.key("esc"); time.sleep(1); a.key("esc")
    a.click(1449, 114); a.do("console"); a.type("version"); a.key("enter"); a.do("console-version", 3)
    a.palette("Import remotes", "import"); a.click(711, 444); a.do("import-filezilla")
    a.close()

def third():
    look = "(New-Object -ComObject Shell.Application).Windows() | % { $_.Document.Folder.Self.Path + ' | ' + (($_.Document.SelectedItems() | % Name) -join '|'); $_.Quit() }"
    os.makedirs(r"C:\Work\Two words", exist_ok=True); open(r"C:\Work\Two words\letter.txt", "w").write("x")
    print(ps(r"Add-AppxPackage C:\dl\airclone.msix"))
    fam = ps("(Get-AppxPackage *irclone*).PackageFamilyName"); appid = ps("(Get-AppxPackage *irclone* | Get-AppxPackageManifest).Package.Applications.Application.Id")
    seed()
    a = Any("third", ["explorer.exe", rf"shell:AppsFolder\{fam}!{appid}"])
    for folder, key in ((r"C:\Work\Letters", "hel"), (r"C:\Work\Two words", "let")):
        a.go(folder); a.type(key); a.do("sel"); a.command("Show in File Explorer"); time.sleep(6)
        print("APP reveal", folder, "->", ps(look)); a.place()
    a.click(304, 24); a.do("split"); a.click(100, 255); a.do("other-side")
    a.drag(330, 215, 1300, 600); a.do("dragged", 1); a.click(1347, 114); a.do("transfers"); a.key("esc")
    a.click(304, 24); a.do("one-side")
    a.wheel(100, 600, 20); a.do("side"); a.click(107, 797); a.do("add-from-side")
    a.click(800, 270); a.type("local"); a.do("local-typed")
    a.click(800, 331); a.do("local-form"); a.key("ctrl+a"); a.type("mydisk"); a.do("named"); a.key("enter"); a.do("connected", 4)
    a.key("esc"); a.do("after-esc")
    a.go("mydisk:C:/Work"); a.do("mydisk", 2)
    a.click(1449, 114); time.sleep(1); a.type("lsd mydisk:"); a.key("enter"); a.do("console-lsd", 4)
    a.type("config show"); a.key("enter"); a.do("console-config", 3); a.click(1449, 114)
    for n, y in (("filezilla", 444), ("winscp", 484), ("cyberduck", 524)):
        a.command("Import remotes"); a.do(n + "-1"); a.click(711, y); a.do(n + "-2"); a.key("tab", "tab"); a.do(n + "-tab")
        a.click(681, 553); a.do(n + "-3", 3); a.key("esc"); time.sleep(1); a.key("esc"); a.do(n + "-4")
    for r in ("Print shop:", "Weather station:"):
        a.go(r); a.do("open-" + r[:5], 4)
    print("conf", ps(r"Get-ChildItem $env:APPDATA\rclone,$env:LOCALAPPDATA\Packages -Recurse -Filter rclone.conf -EA 0 | % { $_.FullName; Get-Content $_.FullName | ? { $_ -notmatch '^pass' } }"))
    a.close(); print(ps("Get-AppxPackage *irclone* | Remove-AppxPackage")); time.sleep(4); left("removed after a remote was made")

def fourth():
    print(ps(r"Add-AppxPackage C:\dl\airclone.msix"))
    fam = ps("(Get-AppxPackage *irclone*).PackageFamilyName"); appid = ps("(Get-AppxPackage *irclone* | Get-AppxPackageManifest).Package.Applications.Application.Id")
    seed()
    a = Any("fourth", ["explorer.exe", rf"shell:AppsFolder\{fam}!{appid}"])
    a.wheel(100, 600, 20); a.click(107, 797); a.do("add")
    a.click(800, 270); a.type("local"); a.do("typed"); a.click(700, 414); a.do("form", 2)
    a.click(797, 362); a.key("ctrl+a"); a.type("mydisk"); a.do("named"); a.click(983, 690); a.do("connected", 5)
    a.key("esc"); a.do("after"); a.wheel(100, 600, 20); a.do("list"); a.click(107, 797); a.do("clicked", 3)
    a.go("mydisk:"); a.do("mydisk", 3)
    a.click(1449, 114); time.sleep(1); a.type("lsd mydisk:"); a.key("enter"); a.do("lsd", 5); a.click(1449, 114)
    a.command("Import remotes"); time.sleep(1); a.click(711, 524); a.do("cd"); a.click(681, 532); a.do("cd-done", 3)
    a.close()

ROUND = (prepare, fourth)
for step in ROUND:
    print("=====", step.__name__, flush=True)
    try: step()
    except (Exception, SystemExit): traceback.print_exc(file=sys.stdout); screen("failed-" + step.__name__)
    for p in running(): p.kill()
