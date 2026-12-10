"""Prepare a disposable native UI regression place. Delay only the local display consumer."""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET
import runpy

HERE=Path(__file__).resolve().parent
def build(product, output, robot_fixture):
    if output.exists() or output.resolve() == product.resolve():
        raise ValueError('Use a new local output Place path')
    with TemporaryDirectory() as folder:
        with_robot = Path(folder) / 'robot.rbxlx'
        runpy.run_path(str(robot_fixture))['build'](product, with_robot)
        tree = ET.parse(with_robot)
    boot, = (s for s in tree.iter('Item') if s.get('class')=='LocalScript'
              and s.findtext("Properties/string[@name='Name']")=='Bootstrap')
    source=boot.find("Properties/*[@name='Source']")
    marker='gameplayView.OnClientEvent:Connect(function(payload: View)'
    assert source is not None and source.text and source.text.count(marker)==1
    source.text=source.text.replace(marker,'local qaHeldPower = nil\n\tlocal qaHeldRun = nil\n\tlocal qaHeldNonce = nil\n\t'+marker+'''
        -- Private QA copy only. Keep incoming server readings separate from delivered readings.
        local mode = playerGui:GetAttribute("R01DelayMode")
        playerGui:SetAttribute("R01IncomingWindow", payload.power and payload.power.windowEndMs)
        playerGui:SetAttribute("R01IncomingRevision", payload.viewRevision)
        if mode == "PAUSE" then return end
        if mode == "REPEAT" and qaHeldRun == payload.runId and qaHeldNonce == payload.sessionNonce then
            local copy = table.clone(payload)
            copy.power = qaHeldPower
            payload = copy
        else
            qaHeldPower, qaHeldRun, qaHeldNonce = payload.power, payload.runId, payload.sessionNonce
        end
        playerGui:SetAttribute("R01DeliveredWindow", payload.power and payload.power.windowEndMs)
        playerGui:SetAttribute("R01DeliveredRevision", payload.viewRevision)
''')
    stamp='projection = visible :: View'
    if stamp in source.text:
        assert source.text.count(stamp)==1
        source.text=source.text.replace(stamp,stamp+'''
        playerGui:SetAttribute("R01ShownWindow", visible.power and visible.power.windowEndMs)
        local ownerForQA = ClientState.read()
        playerGui:SetAttribute("R01OwnerClock", ownerForQA and ownerForQA.fullSnapshot.activeTimeMs)
''')
    tree.write(output,encoding='utf-8')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('product',type=Path)
    parser.add_argument('output',type=Path)
    parser.add_argument('robot_fixture',type=Path)
    o=parser.parse_args()
    build(o.product,o.output,o.robot_fixture)
