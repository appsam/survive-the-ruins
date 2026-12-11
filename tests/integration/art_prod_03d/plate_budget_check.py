"""Exercise the shipping Atlas and artIn against deterministic EditableImage budget refusals."""
import pathlib
import shutil
import subprocess
import tempfile

ROOT=pathlib.Path(__file__).resolve().parents[3]
HERE=pathlib.Path(__file__).resolve().parent

def main():
    client=ROOT/"src/client"
    code=(client/"Bootstrap.client.luau").read_text()
    begin=code.index("local function artIn(")
    end=code.index('\tlocal icons = art:FindFirstChild("Icons")',begin)
    plate_path=code[begin:end]+"\treturn false\nend\n"
    loader=(client/"art/Atlas.client.luau").read_text()
    with tempfile.TemporaryDirectory() as tmp:
        work=pathlib.Path(tmp)
        shutil.copyfile(client/"art/FieldPlatePixels.luau",work/"FieldPlatePixels.luau")
        fixture=(HERE/"plate_budget.luau").read_text()
        for budget,touch,step in [(1024,False,1),(1024,True,2),(256,False,4),(128,False,8),(0,False,0)]:
            main_lua=fixture.replace("--@ARTIN",plate_path).replace("--@ATLAS",loader)
            main_lua=f"local budget,touch,step={budget},{str(touch).lower()},{step}\n"+main_lua
            (work/"run.luau").write_text(main_lua)
            subprocess.run(["luau",str(work/"run.luau")],cwd=work,check=True)
if __name__=="__main__":main()
