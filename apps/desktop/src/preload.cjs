const {contextBridge,ipcRenderer} = require('electron');
contextBridge.exposeInMainWorld('labs', Object.freeze({
  account: action => ipcRenderer.invoke('labs:account',action),
  openExternal: url => ipcRenderer.invoke('labs:external',url),
  chooseBrowser: () => ipcRenderer.invoke('labs:choose-browser'),
  showData: () => ipcRenderer.invoke('labs:show-data')
}));
