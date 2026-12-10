"""Append UI-only setup to a disposable unpublished copy; requires the ordinary Rojo product."""
import argparse
import runpy
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree

HERE = Path(__file__).resolve().parent

def build(product: Path, target: Path) -> None:
    if target.exists() or product.resolve() == target.resolve():
        raise ValueError('A new output path is required')
    add_mobile = runpy.run_path(str(HERE.parent / 'proto10_mobile/build_fixture.py'))['build']
    with TemporaryDirectory() as work:
        intermediate = Path(work) / 'client-and-engine.rbxlx'
        add_mobile(product, intermediate)
        tree = ElementTree.parse(intermediate)
    main, = (i for i in tree.iter('Item') if i.get('class') == 'Script'
             and i.findtext("Properties/string[@name='Name']") == 'Main')
    source = main.find("Properties/*[@name='Source']")
    assert source is not None and source.text
    for fragment in ['robot-setup.luau', 'equipment-setup.luau', 'timing.luau']:
        source.text += '\n' + (HERE / fragment).read_text()
    tree.write(target, encoding='utf-8')

if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('product', type=Path)
    cli.add_argument('target', type=Path)
    args = cli.parse_args()
    build(args.product, args.target)
