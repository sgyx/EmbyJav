# -*- mode: python ; coding: utf-8 -*-
# 把导入工具（cli.py + 导入规则 + 刮削）打包成 embyjav-tool.exe，随 Windows 安装程序一起装。
# 用法（GitHub Actions 里自动跑，见 .github/workflows/release.yml）：
#   pip install -r backend/requirements.txt pyinstaller
#   pyinstaller backend/embyjav-tool.spec --distpath build_tool
# 用文件夹模式（onedir）而不是单文件：客户端每个操作都要启动它一次，单文件每次都要先解压，慢。
from pathlib import Path
from PyInstaller.utils.hooks import collect_data_files

HERE = Path(SPECPATH)

# 刮削随包带的数据（类型对照表、女优艺名表）；cloudscraper 运行时要读浏览器 UA 数据
datas = [(str(HERE / 'javsp' / 'data'), 'javsp/data')]
datas += collect_data_files('cloudscraper')

# 抓取器按设置里的名字动态导入，PyInstaller 自己找不到，按文件名列出
hiddenimports = ['javsp.web.' + p.stem for p in (HERE / 'javsp' / 'web').glob('*.py')
                 if p.stem != '__init__']

a = Analysis(
    [str(HERE / 'cli.py')],
    pathex=[str(HERE)],
    datas=datas,
    hiddenimports=hiddenimports,
    excludes=['tkinter', 'pytest'],
    noarchive=False,
)
pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name='embyjav-tool',
    # CLI 依赖正常的 stdout/stderr。Dart 在 Windows 用 CREATE_NO_WINDOW 启动，仍不会弹出控制台。
    console=True,
    upx=False,
)
coll = COLLECT(exe, a.binaries, a.datas, strip=False, upx=False, name='embyjav-tool')
