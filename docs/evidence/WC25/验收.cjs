// 在仓库根目录运行 node docs/evidence/WC25/验收.cjs
const {chromium} = require('playwright')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {pathToFileURL} = require('node:url')
const assert = require('node:assert/strict')

async function check() {
  const browser = await chromium.launch({executablePath:'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'})
  const report = []
  try {
    for (const name of ['纸上工作坊','纸样研究室']) {
      const folder = fs.mkdtempSync(path.join(require('node:os').tmpdir(),'wc25-'))
      try {
        execFileSync('/usr/bin/unzip',['-q', path.join(__dirname,name+'-测试示例.zip'),'-d',folder])
        const site = pathToFileURL(folder+'/').href
        for (const width of [1440,1024,768,721,720,390,375,320]) {
          const page = await browser.newPage({viewport:{width,height:860},offline:true})
          await page.route('**/*', r=>r.request().url().startsWith(site) ? r.continue() : r.abort())
          const errors = []
          page.on('console', msg=>console.log(msg.text()))
          page.on('pageerror', e=>errors.push(e.message))
          await page.goto(site+'index.html')
          const stats = await page.evaluate(async () => {
            await Promise.all([...document.images].map(i=>{i.loading='eager';return i.decode()}))
            const nav = [...document.querySelectorAll('nav')]
            const anchors = [...document.querySelectorAll('a[href^="#"]')]
            function brightness(color) {
              const values = color.match(/[0-9.]+/g).slice(0,3).map(n=>Number(n)/(color.startsWith('color(srgb') ? 1 : 255))
              return values.reduce((sum, v, i)=>sum+[0.2126,0.7152,0.0722][i]*(v<=0.04045 ? v/12.92 : ((v+0.055)/1.055)**2.4),0)
            }
            const contrasts = [...document.querySelectorAll('h1,h2,h3,p,a,summary')].filter(el=>el.getClientRects().length).map(el=>{
              const fg = brightness(getComputedStyle(el).color)
              let node = el
              while(node.parentElement && getComputedStyle(node).backgroundColor==='rgba(0, 0, 0, 0)') node=node.parentElement
              const bg = brightness(getComputedStyle(node).backgroundColor)
              const ratio=(Math.max(fg,bg)+0.05)/(Math.min(fg,bg)+0.05)
              if(ratio<4.5) console.log(el.textContent,getComputedStyle(el).color,getComputedStyle(node).backgroundColor)
              return ratio
            })
            return {
              minContrast:Math.min(...contrasts),
              sections:document.querySelectorAll('section').length,
              h1:document.querySelectorAll('h1').length,
              placeholders:document.querySelectorAll('[data-placeholder]').length,
              broken:anchors.filter(a=>!document.getElementById(a.hash.slice(1))).length,
              links:anchors.length, images:document.images.length,
              overflow:Math.max(...[document.documentElement,...nav].map(n=>n.scrollWidth-n.clientWidth)),
              action:document.querySelector('[data-preset="cta"] a')?.getAttribute('href')
            }
          })
          assert.ok(stats.minContrast >= 4.5, name+" "+width+" 字色对比度 "+stats.minContrast)
          assert.equal(stats.sections,6)
          assert.equal(stats.h1,1)
          assert.ok(stats.images>0 && stats.links>=8)
          assert.equal(stats.placeholders+stats.broken+stats.overflow,0)
          assert.equal(stats.action,'mailto:studio@example.invalid')
          if ([1440,375].includes(width)) await page.screenshot({path:path.join(__dirname,name+'-'+width+'.png'),fullPage:true})
          await page.keyboard.press('Tab')
          await page.keyboard.press('Enter')
          await page.waitForFunction(()=>location.hash && scrollY>0,null,{timeout:2500})
          for(const anchor of await page.locator('a[href^="#"]').all()) {
            const fragment=await anchor.getAttribute('href')
            await anchor.click({timeout:2500})
            await page.waitForFunction(id=>{
              const rect=document.getElementById(id.slice(1)).getBoundingClientRect()
              return location.hash===id && rect.top < innerHeight && rect.bottom>0
            },fragment,{timeout:2500})
          }
          if (name==='纸上工作坊') {
            await page.locator('summary').first().click()
            assert.equal(await page.locator('details[open]').count(),1)
          }
          assert.deepEqual(errors,[])
          report.push({name,width,...stats})
          await page.close()
        }
      } finally { fs.rmSync(folder,{recursive:true,force:true}) }
    }
    fs.writeFileSync(path.join(__dirname,'浏览器检查.json'),JSON.stringify(report,null,2)+'\n')
    console.log('通过',report.length,'组离线网页检查')
  } finally {await browser.close()}
}
check().catch(e=>{console.error(e);process.exitCode=1})
