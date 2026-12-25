// 用主题运行时渲染全部内置主题脚本（assets/themes/*.js），按 Dart 端 `themeFromRender` 构造的主题对象结构
// 写出 test/fixtures/builtin_themes.json，让 token / 对比度测试基于脚本的真实产出运行。
//
// 修改主题脚本或运行时后，在项目根目录执行：
//   node tool/render_builtin_themes.mjs          # 重写基准文件
//   node tool/render_builtin_themes.mjs --check  # 基准过期时以非零码退出
import fs from 'node:fs'
import vm from 'node:vm'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const runtime = fs.readFileSync(path.join(root, 'assets/script/theme-runtime.js'), 'utf8')
const ids = JSON.parse(fs.readFileSync(path.join(root, 'assets/themes/index.json'), 'utf8'))
const out = path.join(root, 'test/fixtures/builtin_themes.json')

const themes = []
for (const id of ids) {
  // 每个主题用独立的 vm 上下文，避免脚本之间互相污染全局状态。
  const ctx = vm.createContext({})
  vm.runInContext(runtime, ctx)
  vm.runInContext(fs.readFileSync(path.join(root, `assets/themes/${id}.js`), 'utf8'), ctx, { filename: `${id}.js` })
  const desc = JSON.parse(vm.runInContext('__museloThemeHost.describe()', ctx))
  // 同时支持深浅色的主题各渲染一份，id 加 @light / @dark 后缀。
  const sides = desc.appearance === 'both' ? [false, true] : [desc.appearance === 'dark']
  for (const dark of sides) {
    const r = JSON.parse(vm.runInContext(`__museloThemeHost.render(${JSON.stringify(JSON.stringify({ dark, options: {}, platform: 'android', locale: 'en-us' }))})`, ctx))
    themes.push({
      id: sides.length > 1 ? `${id}${dark ? '@dark' : '@light'}` : id,
      isDark: r.dark,
      config: {
        themeColors: { ...r.palette, 'c-theme': r.swatch },
        extInfo: {
          'c-app-background': r.background.app,
          'c-main-background': r.background.main,
          'bg-image': r.background.image ?? '',
          'bg-image-position': r.background.position ?? 'center',
          'bg-image-size': r.background.size ?? 'cover',
          'c-badge-primary': r.badges.primary,
          'c-badge-secondary': r.badges.secondary,
          'c-badge-tertiary': r.badges.tertiary,
        },
      },
      typography: r.typography,
    })
  }
}

const text = JSON.stringify(themes, null, 2) + '\n'
if (process.argv.includes('--check')) {
  const current = fs.existsSync(out) ? fs.readFileSync(out, 'utf8') : ''
  if (current !== text) {
    console.error('test/fixtures/builtin_themes.json is stale; run node tool/render_builtin_themes.mjs')
    process.exit(1)
  }
  console.log('fixture up to date:', themes.length, 'themes')
} else {
  fs.mkdirSync(path.dirname(out), { recursive: true })
  fs.writeFileSync(out, text)
  console.log('wrote', path.relative(root, out), themes.length, 'themes')
}
