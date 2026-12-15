#!/usr/bin/env node
// Copyright 2013 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/**
 * skwasm を BrowserOS のターゲット wasm32-unknown-linux-musl の共有ライブラリ
 * libskwasm.so として組む。GN の engine 全体は使わず、
 *
 *   1. ツールチェーン（clang・sysroot）を browser-system-libs の sdk() で用意する
 *   2. Skia（engine の DEPS の skia_revision）と、使う third_party だけを取る
 *   3. Skia を Skia 自身の GN で静的に組む（CPU だけ。GL・Ganesh は切る）
 *   4. display_list・impeller/geometry・fml（使う分）・skwasm の .cc を
 *      ninja で -fPIC のまま組み、-shared で libskwasm.so にリンクする
 *
 * 変種は skwasm_heavy 相当（ICU を内蔵した段落・アニメーション画像）。
 *
 * 使い方:
 *   BROWSER_SYSTEM_LIBS=<packages>/packages/browser-system-libs \
 *   BROWSER_HOST_LLVM=<host-llvm>/build \
 *   node build.mjs --out <作業場> [--toolchain <sdk() の置き場>] [--test]
 *
 *   --test を付けると、.so の export を直接呼んで矩形と文字を描き、PNG に書く
 *   小さな実行ファイル（skwasm_smoke）も組む。
 *
 * 出来るもの: <作業場>/out/libskwasm.so（--test なら <作業場>/out/skwasm_smoke も）
 */
import {execFileSync} from 'node:child_process'
import {existsSync, mkdirSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync, chmodSync} from 'node:fs'
import {dirname, join, relative, resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {cpus} from 'node:os'

const here = dirname(fileURLToPath(import.meta.url))
const flutterDir = resolve(here, '..', '..') // engine/src/flutter
const engineSrc = resolve(flutterDir, '..') // engine/src
const repoRoot = resolve(engineSrc, '..', '..')

const args = process.argv.slice(2)
const option = (name) => {
  const i = args.indexOf(name)
  return i >= 0 ? args[i + 1] : undefined
}
const work = resolve(option('--out') ?? join(process.cwd(), 'skwasm-browseros'))
const withTest = args.includes('--test')

const run = (command, commandArgs, options = {}) => {
  console.log(`$ ${[command, ...commandArgs].join(' ')}`)
  execFileSync(command, commandArgs, {stdio: 'inherit', ...options})
}

// ---------------------------------------------------------------------------
// 1. ツールチェーン
// ---------------------------------------------------------------------------
const systemLibs = process.env.BROWSER_SYSTEM_LIBS
if (!systemLibs || !existsSync(join(systemLibs, 'sdk.mjs'))) {
  throw new Error('BROWSER_SYSTEM_LIBS に packages/browser-system-libs の場所を渡すこと')
}
const {sdk, ensureWasiSdk} = await import(join(systemLibs, 'sdk.mjs'))
// --toolchain で、前に sdk() で用意した置き場を使い回せる（sysroot の組み立てに数分かかる）
const toolRoot = resolve(option('--toolchain') ?? join(work, 'toolchain'))
const tools = sdk({wasiSdk: ensureWasiSdk({buildRoot: toolRoot}), buildRoot: toolRoot})

// GN と ninja に渡す包み。的・sysroot・スレッド版（BrowserOS の libc.so は共有メモリの 1 本だけ）
const tc = join(work, 'tc')
mkdirSync(tc, {recursive: true})
const wrap = (name, tool, flags) => {
  const file = join(tc, name)
  writeFileSync(file, `#!/bin/sh\nexec ${tool} ${flags.join(' ')} "$@"\n`)
  chmodSync(file, 0o755)
  return file
}
const targetFlags = [...tools.cflags, '-fwasm-exceptions', '-matomics', '-mbulk-memory']
const cc = wrap('cc', tools.cc, targetFlags)
const cxx = wrap('cxx', tools.cxx, targetFlags)
const ar = wrap('ar', tools.ar, [])

// ---------------------------------------------------------------------------
// 2. Skia と third_party
// ---------------------------------------------------------------------------
const deps = readFileSync(join(repoRoot, 'DEPS'), 'utf8')
const skiaRevision = deps.match(/'skia_revision':\s*'([0-9a-f]{40})'/)[1]
const skiaDir = join(work, 'skia')

const shallowFetch = (dir, url, revision) => {
  if (existsSync(join(dir, '.git'))) {
    const head = execFileSync('git', ['-C', dir, 'rev-parse', 'HEAD'], {encoding: 'utf8'}).trim()
    if (head === revision) return
    rmSync(dir, {recursive: true, force: true})
  }
  mkdirSync(dir, {recursive: true})
  run('git', ['-C', dir, 'init', '-q'])
  run('git', ['-C', dir, 'remote', 'add', 'origin', url])
  run('git', ['-C', dir, 'fetch', '-q', '--depth', '1', 'origin', revision])
  run('git', ['-C', dir, 'checkout', '-q', 'FETCH_HEAD'])
}

shallowFetch(skiaDir, 'https://skia.googlesource.com/skia', skiaRevision)

// skia の DEPS のうち、組むのに使うものだけを取る
const externals = ['freetype', 'harfbuzz', 'icu', 'libpng', 'zlib', 'libwebp', 'libjpeg-turbo', 'wuffs', 'expat']
const skiaDeps = readFileSync(join(skiaDir, 'DEPS'), 'utf8')
for (const name of externals) {
  const m = skiaDeps.match(new RegExp(`"third_party/externals/${name}"\\s*:\\s*"([^@"]+)@([0-9a-f]+)"`))
  if (!m) throw new Error(`skia の DEPS に ${name} が無い`)
  shallowFetch(join(skiaDir, 'third_party', 'externals', name), m[1], m[2])
}
// fml/trace_event.h が読む Dart の見出し（中身は使わない。FLUTTER_RELEASE で計時は切れる）
const dartRevision = deps.match(/'dart_revision':\s*'([0-9a-f]{40})'/)[1]
const dartInclude = join(work, 'inc', 'third_party', 'dart', 'runtime', 'include')
mkdirSync(dartInclude, {recursive: true})
for (const header of ['dart_api.h', 'dart_tools_api.h']) {
  const file = join(dartInclude, header)
  if (existsSync(file)) continue
  const url = `https://dart.googlesource.com/sdk/+/${dartRevision}/runtime/include/${header}?format=TEXT`
  console.log(`fetching ${url}`)
  const base64 = execFileSync('curl', ['-fsSL', url], {encoding: 'utf8'})
  writeFileSync(file, Buffer.from(base64, 'base64'))
}
if (!existsSync(join(skiaDir, 'bin', 'gn'))) run('python3', [join(skiaDir, 'bin', 'fetch-gn')], {cwd: skiaDir})

// target_os="linux" と target_cpu="wasm" を両立させる（Skia は wasm なら target_os を
// "wasm" に決め打ちする）
const buildConfig = join(skiaDir, 'gn', 'BUILDCONFIG.gn')
const buildConfigText = readFileSync(buildConfig, 'utf8')
const pinned = 'if (target_cpu == "wasm") {\n  target_os = "wasm"'
if (buildConfigText.includes(pinned)) {
  writeFileSync(buildConfig, buildConfigText.replace(pinned, 'if (target_cpu == "wasm" && target_os == "") {\n  target_os = "wasm"'))
}

// ---------------------------------------------------------------------------
// 3. Skia を GN で組む
// ---------------------------------------------------------------------------
// Flutter の //flutter/skia の skia_public と同じ定義（flutter/skia/flutter_defines.gni）
const flutterSkiaDefines = [
  'SK_DISABLE_LEGACY_INIT_DECODERS',
  'SK_ENABLE_DUMP_GPU',
  'SK_LEGACY_IGNORE_DRAW_VERTICES_BLEND_WITH_NO_SHADER',
  'SK_DISABLE_LEGACY_MOCK_BACKENDSURFACE',
  'SK_DISABLE_LEGACY_SHADERCONTEXT',
  'SK_DISABLE_LOWP_RASTER_PIPELINE',
  'SK_FORCE_RASTER_PIPELINE_BLITTER',
  'SK_DISABLE_EFFECT_DESERIALIZATION',
]
const skiaOut = join(skiaDir, 'out', 'browseros')
mkdirSync(skiaOut, {recursive: true})
const gnString = (value) => JSON.stringify(value)
const skiaArgs = {
  target_os: 'linux',
  target_cpu: 'wasm',
  is_official_build: true,
  is_component_build: false,
  cc,
  cxx,
  ar,
  // 共有ライブラリに入れるので全体を -fPIC。setjmp/longjmp は wasm の例外で（libpng・libjpeg）
  extra_cflags: ['-fPIC', ...flutterSkiaDefines.map((d) => `-D${d}`), '-mllvm', '-wasm-enable-sjlj'],
  // GPU は後で EGL/GLES で足す。今は CPU のラスターだけ
  skia_use_gl: false,
  skia_enable_ganesh: false,
  skia_enable_graphite: false,
  skia_use_vulkan: false,
  skia_use_webgpu: false,
  skia_use_angle: false,
  skia_use_fontconfig: false,
  skia_use_x11: false,
  skia_use_perfetto: false,
  skia_use_partition_alloc: false,
  skia_use_system_freetype2: false,
  skia_use_system_harfbuzz: false,
  skia_use_system_icu: false,
  skia_use_system_libjpeg_turbo: false,
  skia_use_system_libpng: false,
  skia_use_system_libwebp: false,
  skia_use_system_zlib: false,
  skia_enable_tools: false,
  skia_enable_pdf: false,
  skia_enable_skottie: false,
  skia_use_dng_sdk: false,
  skia_use_expat: false,
  skia_use_lua: false,
  skia_use_libavif: false,
  skia_use_libjxl_decode: false,
  skia_use_libgrapheme: false,
  skia_pdf_subset_harfbuzz: false,
  // ここから下は Flutter の tools/gn の wasm 設定（to_gn_wasm_args）に合わせる
  skia_use_icu: true,
  skia_use_harfbuzz: true,
  skia_use_freetype: true,
  skia_use_fontations: false,
  skia_use_wuffs: true,
  skia_use_zlib: true,
  skia_use_libpng_encode: true,
  skia_use_libjpeg_turbo_encode: false,
  skia_use_no_jpeg_encode: true,
  skia_use_libwebp_encode: false,
  skia_use_no_webp_encode: true,
  skia_enable_fontmgr_custom_directory: false,
  skia_enable_fontmgr_custom_embedded: true,
  skia_enable_fontmgr_custom_empty: true,
  skia_enable_skshaper: true,
  skia_enable_skparagraph: true,
  skia_enable_skunicode: true,
}
const gnArgs = Object.entries(skiaArgs)
  .map(([k, v]) => `${k} = ${Array.isArray(v) ? `[${v.map(gnString).join(', ')}]` : typeof v === 'string' ? gnString(v) : v}`)
  .join('\n')
writeFileSync(join(skiaOut, 'args.gn'), gnArgs + '\n')
run(join(skiaDir, 'bin', 'gn'), ['gen', relative(skiaDir, skiaOut)], {cwd: skiaDir})
// pathops は Skia の中では PDF などからしか引かれないが、skwasm（path_combine）が使う
run('ninja', ['-C', skiaOut, 'skia', 'skshaper', 'skunicode', 'skparagraph', 'pathops'])
const pathopsObjects = readdirSync(join(skiaOut, 'obj', 'src', 'pathops'))
  .filter((name) => name.endsWith('.o'))
  .map((name) => join(skiaOut, 'obj', 'src', 'pathops', name))

const skiaLibs = [
  'libskparagraph.a',
  'libskshaper.a',
  'libskunicode_icu.a',
  'libskunicode_core.a',
  'libskia.a',
  'libharfbuzz.a',
  'libfreetype2.a',
  'libicu.a',
  'libpng.a',
  'libjpeg.a',
  'libjpeg12.a',
  'libjpeg16.a',
  'libwebp.a',
  'libwebp_sse41.a',
  'libwuffs.a',
  'libzlib.a',
  'libskcms.a',
].map((name) => join(skiaOut, name))

// Skia の公開の定義（skparagraph の defines を写す。SK_R32_SHIFT など、見出しの
// 中身が変わるものを Flutter 側と揃える）
const skparagraphNinja = readFileSync(join(skiaOut, 'obj', 'modules', 'skparagraph', 'skparagraph.ninja'), 'utf8')
const skiaDefines = skparagraphNinja.match(/^defines = (.*)$/m)[1].split(/\s+/).filter(Boolean)

// ---------------------------------------------------------------------------
// 4. skwasm を組む
// ---------------------------------------------------------------------------
// "third_party/skia/..." を取った Skia に向ける
const inc = join(work, 'inc')
mkdirSync(join(inc, 'third_party'), {recursive: true})
if (!existsSync(join(inc, 'third_party', 'skia'))) symlinkSync(skiaDir, join(inc, 'third_party', 'skia'))
// "flutter/third_party/skia/..." も同じ Skia に向ける（ほかの "flutter/..." は engine/src に落ちる）
mkdirSync(join(inc, 'flutter', 'third_party'), {recursive: true})
if (!existsSync(join(inc, 'flutter', 'third_party', 'skia'))) symlinkSync(skiaDir, join(inc, 'flutter', 'third_party', 'skia'))

const displayListSources = readGnSources(join(flutterDir, 'display_list', 'BUILD.gn'), ['dl_path', 'display_list'])
const geometrySources = readGnSources(join(flutterDir, 'impeller', 'geometry', 'BUILD.gn'), ['geometry'])
  .map((s) => `impeller/geometry/${s}`)
// FLUTTER_RELEASE では trace_event.cc の計時は空の関数になる
const fmlSources = ['fml/logging.cc', 'fml/log_settings.cc', 'fml/log_settings_state.cc', 'fml/trace_event.cc']
const skwasmSources = [
  'canvas.cc',
  'contour_measure.cc',
  'data.cc',
  'filters.cc',
  'fonts.cc',
  'image.cc',
  'live_objects.cc',
  'paint.cc',
  'path.cc',
  'picture.cc',
  'runtime.cc',
  'shaders.cc',
  'stack_ops.S',
  'string.cc',
  'surface.cc',
  'text/line_metrics.cc',
  'text/paragraph.cc',
  'text/paragraph_builder.cc',
  'text/paragraph_style.cc',
  'text/strut_style.cc',
  'text/text_style.cc',
  'vertices.cc',
  // skwasm_heavy
  'animated_image.cc',
  'text/paragraph_builder_builtin_icu.cc',
  // Skia の CPU 版
  'canvas_text_skia.cc',
  'images_skia.cc',
  'render_context_skia.cc',
  'shaders_skia.cc',
].map((s) => `skwasm/${s}`)
const sources = [
  ...displayListSources.map((s) => `display_list/${s}`),
  ...geometrySources,
  ...fmlSources,
  ...skwasmSources,
]

const out = join(work, 'out')
mkdirSync(out, {recursive: true})
const cxxflags = [
  '-std=c++20',
  '-fPIC',
  '-O2',
  '-DNDEBUG',
  '-DFLUTTER_RELEASE=1',
  '-fno-exceptions',
  '-fno-rtti',
  '-fvisibility=hidden',
  '-fvisibility-inlines-hidden',
  '-Wno-deprecated-declarations',
  ...skiaDefines,
  `-I${inc}`,
  `-I${engineSrc}`,
  `-I${flutterDir}`,
  `-I${skiaDir}`,
]
const objOf = (source) => join(out, 'obj', source.replace(/\.(cc|S)$/, '.o'))
const ninjaLines = [
  `cxx = ${cxx}`,
  `cc = ${cc}`,
  `cxxflags = ${cxxflags.join(' ')}`,
  'rule cxx',
  '  command = $cxx -MMD -MF $out.d $cxxflags -c $in -o $out',
  '  depfile = $out.d',
  '  deps = gcc',
  '  description = CXX $out',
  'rule asm',
  '  command = $cc -fPIC -c $in -o $out',
  '  description = ASM $out',
  'rule link',
  '  command = $cxx $ldflags $in $libs -o $out',
  '  description = LINK $out',
]
const objects = []
for (const source of sources) {
  const object = objOf(source)
  objects.push(object)
  ninjaLines.push(`build ${object}: ${source.endsWith('.S') ? 'asm' : 'cxx'} ${join(flutterDir, source)}`)
}
const so = join(out, 'libskwasm.so')
const exportsRsp = join(out, 'exports.rsp')
// libc++.so・libc.so は NEEDED に残し、世界の共有のものを使う。自分の定義へは
// -Bsymbolic で結ぶ（同じ名前のものが別の .so から横取りされないように）。
// -shared の wasm-ld は既定の可視性の名前を全部 export する（FreeType の FT_* など）ので、
// --no-export-dynamic にして、skwasm の C の関数（exports.rsp）だけを出す
ninjaLines.push(`build objects: phony ${objects.join(' ')}`)
ninjaLines.push(`build ${so}: link ${objects.join(' ')} ${pathopsObjects.join(' ')} | ${skiaLibs.join(' ')} ${exportsRsp}`)
ninjaLines.push(`  ldflags = -shared -fPIC -Wl,-Bsymbolic -Wl,-soname,libskwasm.so -Wl,--no-export-dynamic @${exportsRsp}`)
ninjaLines.push(`  libs = -Wl,--start-group ${skiaLibs.join(' ')} -Wl,--end-group`)
const targets = [so]
if (withTest) {
  const smoke = join(out, 'skwasm_smoke')
  const smokeObject = join(out, 'obj', 'skwasm_smoke.o')
  ninjaLines.push(`build ${smokeObject}: cxx ${join(here, 'smoke.cc')}`)
  ninjaLines.push(`build ${smoke}: link ${smokeObject} | ${so}`)
  ninjaLines.push(`  ldflags = -fPIC`)
  ninjaLines.push(`  libs = -L${out} -lskwasm`)
  targets.push(smoke)
}
writeFileSync(join(out, 'build.ninja'), ninjaLines.join('\n') + '\n')
const jobs = String(cpus().length)
run('ninja', ['-C', out, '-j', jobs, 'objects'])

// skwasm の .o が定義する C の名前（C++ の名前は _Z で始まる）を export にする
const skwasmObjects = objects.filter((object) => object.startsWith(join(out, 'obj', 'skwasm') + '/'))
const defined = execFileSync(tools.nm, ['--defined-only', '--extern-only', '--format=just-symbols', ...skwasmObjects], {
  encoding: 'utf8',
  maxBuffer: 64 * 1024 * 1024,
})
  .split('\n')
  .map((line) => line.trim())
  .filter((name) => name && !name.endsWith(':') && !name.startsWith('_Z'))
const rsp = [...new Set(defined)].sort().map((name) => `-Wl,--export=${name}`).join('\n') + '\n'
if (!existsSync(exportsRsp) || readFileSync(exportsRsp, 'utf8') !== rsp) writeFileSync(exportsRsp, rsp)

run('ninja', ['-C', out, '-j', jobs, ...targets])
console.log(`built ${so}`)

/**
 * BUILD.gn の source_set などから、名前を挙げたものの sources のうち .cc だけを返す
 * （単体テストとベンチマークは外す）。
 */
function readGnSources(file, names) {
  const text = readFileSync(file, 'utf8')
  const result = []
  for (const name of names) {
    const start = text.search(new RegExp(`\\(\\s*"${name}"\\s*\\)\\s*\\{`))
    if (start < 0) throw new Error(`${file} に ${name} が無い`)
    const body = text.slice(start)
    const m = body.match(/sources\s*=\s*\[([^\]]*)\]/)
    for (const s of m[1].matchAll(/"([^"]+\.cc)"/g)) {
      if (!/unittest|_benchmarks?\.cc$/.test(s[1])) result.push(s[1])
    }
  }
  return result
}
