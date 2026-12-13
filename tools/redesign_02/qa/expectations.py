"""Limited expectations for the local playtest. Preserve and always report all legacy runs."""
def change(key, code):
    rows={
        'unit/ui_redesign_localization/catalog_spec': [
            ('"대상을 찾을 수 없습니다"', '"닿지 않는다"')],
        'unit/proto02/enemy_spec': [
            ('assert((n.world.read("facilities", "cover") :: Value.Dictionary).hp ~= 100)',
             'assert((n.world.read("facilities", "cover") :: Value.Dictionary).hp == 100 and assert(Player.read(n.world)).hp < 100)'),
            ('DAY 15 breaker facility attack passed','DAY 15 breaker attacks accessible player and ignores adjacent cover passed'),
            ('math.abs(position.z - 1.8)', 'math.abs(position.z - 1.35)'),
            ('f.pose(1) -- Any new target location invalidates the accepted route.',
             'f.pose(1) -- A one-stud correction keeps an accepted detour; advance by exactly the daytime step.'),
            ('assert(unit(f.world, 1).position.z == position.z)',
             'assert(math.abs(unit(f.world, 1).position.z-position.z-1.35)<0.001)')],
        'integration/proto10_mobile/client_spec':[
            ('assert(#feedback == 5 and feedback[5] == "INVALID_TARGET")\nreceive("Action.End", "OK")',
             'assert(#feedback == 4 and feedback[4]=="OK")\nhold.release()\nassert(last==nil,"no extra End for retired server token")'),
            ('assert(#feedback == 7 and feedback[7] == "STALE_RUN")',
             'assert(#feedback == 6 and feedback[6] == "STALE_RUN")')]
    }
    for a,b in rows.get(key,[]):
        assert code.count(a)==1, (key,a)
        code=code.replace(a,b)
    return code
