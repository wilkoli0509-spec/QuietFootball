#!/usr/bin/env python3
"""Create an offline review page only from actual exported test screenshots."""
from pathlib import Path
import html
import sys
from urllib.parse import quote
root=Path(sys.argv[1])
images=sorted((root/'Screenshots').rglob('*.png'))
items=''.join(f'<figure><img loading="lazy" alt="原生测试截图" src="{quote(p.relative_to(root).as_posix())}"><figcaption>{html.escape(p.name)}</figcaption></figure>' for p in images)
message=(f'已导出 {len(images)} 张测试截图。请同时查看 STATUS.txt 和 run.log；截图存在不等于全部测试通过。'
         if images else '尚无可审核截图。请查看 STATUS.txt 和 run.log。不能把本页当作原生界面已验证的证明。')
(root/'review.html').write_text('''<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>静球 · 原生画面审核</title><style>body{font:16px/1.6 system-ui,sans-serif;margin:30px;background:#f2f4f7;color:#1a2230}main{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,380px));gap:24px}figure{margin:0}img{width:100%;border:1px solid #d7dce4;border-radius:16px}figcaption{font-size:13px;overflow-wrap:anywhere}p{max-width:850px}</style><h1>静球 · 原生画面审核</h1><p>'''+html.escape(message)+'''</p><p>审核重点：中文名称易读、比分明显、三次以内找到目标比赛、返回顺畅、收藏结果清楚、浅深色都清晰。最终触摸体验仍需 iPhone 实机验收。</p><main>'''+items+'</main></html>',encoding='utf-8')
print(f'Review page generated from {len(images)} existing screenshots.')
