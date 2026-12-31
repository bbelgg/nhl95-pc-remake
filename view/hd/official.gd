extends RefCounted
const PLAIN=[699,700,701,702,872,873,874,875]

# Some animation tracks address the other HD atlas. Alias the exact cell
# before V11 indexes the referee by texture. No change to sprite IDs or timing.
static func route(pack,base):
    var inventory=JSON.parse_string(FileAccess.get_file_as_string(base+"/src/inventory.json"))
    for record in inventory.records:
        for id in record.outside_slot_atlas:
            var f=int(id)
            if int(record.slot)<12:
                for side in 2:
                    if not pack.banks[side].has(f):pack.banks[side][f]=pack.banks[2][f]
            elif not pack.banks[2].has(f):
                pack.banks[2][f]=pack.banks[0][f]

    # The captain with the Cup and four men with raised sticks were baked without
    # their team colors. The game's own pictures have them.
    for side in 2:
        for f in PLAIN:pack.banks[side].erase(f)

    # The shared bench-door figures have their own shapes and pivots. Give
    # each side a distinct registration texture so both uniforms can use it.
    for side in 2:
        for f in range(876,880):
            var source=pack.banks[2][f]
            pack.banks[side][f]=[source[0].duplicate(),source[1]]
            var patch=pack.patches[side][f+4].duplicate()
            # Place the badge shadow in the native silhouette's bounds.
            var size=source[0].get_size()/5.
            var bounds=patch[4]
            var shift=(size-pack.banks[side][f+4][0].get_size()/5.)*.5
            if f==877:shift.y*=2
            patch[4]=[size.x-bounds[2]-shift.x,bounds[1]+shift.y,
                      size.x-bounds[0]-shift.x,bounds[3]+shift.y]
            pack.patches[side][f]=patch

# Reuse both atlas pages, with independent trim for the shared shape.
static func bench(stage):
    for side in 2:
        var frames=stage.pack.banks[side]
        for f in range(876,880):
            var tex=frames[f][0]
            var original=stage.bank.get(frames[f+4][0])
            if not original:continue
            var cell=original.duplicate()
            var extra=cell.get_size()-tex.get_size()
            var pad=(extra*.5).floor()
            # 877 loses the upper part of the shared pose. Align the helmet
            # with its lower edge while retaining the complete HD silhouette.
            if f==877:pad.y=extra.y-3
            stage.margins[cell]=Vector4(pad.x,pad.y,extra.x-pad.x,extra.y-pad.y)
            stage.bench_mirrors[tex]=true
            stage.bank[tex]=cell
