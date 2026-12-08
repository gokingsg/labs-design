const {app,BrowserWindow,dialog,ipcMain,Menu,safeStorage,screen,session,shell} = require('electron');
const {fork} = require('node:child_process');
const {join,resolve} = require('node:path');
const {createAlphaLogin} = require('./alpha/alpha-login.cjs');
const {createSealedFile} = require('./alpha/sealed-file.cjs');

app.setName('Labs Design');
if (process.env.LABS_DATA_ROOT) app.setPath('userData',resolve(process.env.LABS_DATA_ROOT));

let window = null, child = null, base = '', closing = false, stopped = false, failures = 0;
let auth;
const dataRoot = app.getPath('userData');

function sendAccount(state = auth.state(), snapshot = auth.snapshot()) {
  if (child?.connected) child.send({type:'account',state,snapshot},()=>{});
}

function startService() {
  return new Promise((ready,fail) => {
    const processChild = fork(join(__dirname,'../../server/src/main.mjs'),[],{
      env:{...process.env,ELECTRON_RUN_AS_NODE:'1',LABS_DATA_ROOT:dataRoot},
      stdio:['ignore','inherit','inherit','ipc']
    });
    child = processChild;
    let started = false;
    const deadline = setTimeout(() => {processChild.kill(); fail(new Error('本机服务启动超时。'));},10000);
    processChild.on('error',error=>{clearTimeout(deadline);fail(error);});
    processChild.on('message',message => {
      if (message.type === 'ready') {
        const previous = base;
        base = `http://127.0.0.1:${message.port}`;
        clearTimeout(deadline);
        started = true;
        sendAccount();
        if (window && previous !== base) void window.loadURL(base);
        ready();
      }
      if (message.type === 'expired') auth.expired(message.revision);
      if (message.type === 'error') {clearTimeout(deadline);fail(new Error(message.message));}
    });
    processChild.once('exit',() => {
      clearTimeout(deadline);
      if (child === processChild) child = null;
      if (!started) return fail(new Error('本机服务没有启动。'));
      if (closing) return;
      if (++failures <= 3) void startService().then(()=>window?.webContents.reload()).catch(crash);
      else crash(new Error('本机服务反复退出。'));
    });
  });
}
function crash(error) {
  dialog.showErrorBox('Labs Design 服务不可用',error.message);
  app.quit();
}
function external(raw) {
  const url = new URL(raw);
  if (!['http:','https:'].includes(url.protocol) || url.username || url.password) throw new Error('只能打开有效的网页链接。');
  return shell.openExternal(url.href);
}
function trusted(event) {
  if (!event.senderFrame || event.senderFrame !== event.sender.mainFrame || new URL(event.senderFrame.url).origin !== base) {
    throw new Error('当前页面无法访问桌面操作。');
  }
}
function openWindow() {
  const area = screen.getPrimaryDisplay().workAreaSize;
  window = new BrowserWindow({
    width:Math.min(1440,area.width-24),height:Math.min(900,area.height-28),minWidth:900,minHeight:640,
    backgroundColor:'#fcfcf9',
    webPreferences:{contextIsolation:true,nodeIntegration:false,sandbox:true,preload:join(__dirname,'preload.cjs')}
  });
  window.webContents.setWindowOpenHandler(()=>({action:'deny'}));
  window.webContents.on('will-navigate',(event,url)=>{if (new URL(url).origin!==base) event.preventDefault();});
  window.webContents.on('will-redirect',(event,url)=>{if (new URL(url).origin!==base) event.preventDefault();});
  window.webContents.once('did-finish-load',()=>console.log('Labs Design 窗口已加载。'));
  window.on('closed',()=>{window=null;});
  void window.loadURL(base);
}
if (!app.requestSingleInstanceLock()) app.quit();
else {
  process.once('SIGTERM',()=>app.quit());
  app.on('second-instance',()=>{
    if (!window && base) openWindow();
    if (window?.isMinimized()) window.restore();
    window?.focus();
  });
  app.on('activate',()=>{if (!window && base && !closing) openWindow();});
  app.on('window-all-closed',()=>app.quit());
  app.on('before-quit',event=>{
    closing=true;
    if (!child || stopped) return;
    event.preventDefault();
    const processChild = child;
    const deadline = setTimeout(()=>processChild.kill('SIGKILL'),8000);
    processChild.once('exit',()=>{clearTimeout(deadline);stopped=true;app.quit();});
    if (processChild.connected) processChild.send({type:'close'},()=>{});
    else processChild.kill();
  });
  app.whenReady().then(async ()=>{
    Menu.setApplicationMenu(Menu.buildFromTemplate([
      {label:'Labs Design',submenu:[{role:'about',label:'关于 Labs Design'},{type:'separator'},{role:'quit',label:'退出 Labs Design'}]},
      {label:'编辑',submenu:[{role:'undo',label:'撤销'},{role:'redo',label:'重做'},{type:'separator'},
        {role:'cut',label:'剪切'},{role:'copy',label:'复制'},{role:'paste',label:'粘贴'},{role:'selectAll',label:'全选'}]},
      {label:'窗口',submenu:[{role:'minimize',label:'最小化'},{role:'zoom',label:'缩放'}]}
    ]));
    session.defaultSession.setPermissionRequestHandler((_contents,permission,callback)=>callback(permission==='fullscreen'));
    session.defaultSession.setPermissionCheckHandler((_contents,permission)=>permission==='fullscreen');
    auth = createAlphaLogin({storage:createSealedFile(join(dataRoot,'alpha.session'),safeStorage),openBrowser:external,onChange:sendAccount});
    ipcMain.handle('labs:account',(event,action)=>{
      trusted(event);
      if (action==='login') {void auth.login();return auth.state();}
      if (action==='cancel') return auth.cancel();
      if (action==='logout') return auth.logout();
      return auth.state();
    });
    ipcMain.handle('labs:external',(event,url)=>{trusted(event);return external(url);});
    ipcMain.handle('labs:show-data',event=>{trusted(event);return shell.openPath(dataRoot);});
    ipcMain.handle('labs:choose-browser',async event=>{
      trusted(event);
      const result=await dialog.showOpenDialog(window,{title:'选择 Chromium 可执行文件',properties:['openFile','treatPackageAsDirectory']});
      return result.filePaths[0] ?? '';
    });
    await startService();
    openWindow();
    void auth.restore();
  }).catch(crash);
}
