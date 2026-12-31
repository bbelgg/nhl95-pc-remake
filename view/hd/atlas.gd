extends RefCounted
# The base cels. Each has a row of its own, but the light and the dark cel of a
# pose share their pixels. The ones that the illustrated poses always replace have
# page -1 in kept.bin and get an empty stand-in. tools/pack-stage5.gd reads the
# whole bank, players.bin, with the same code.
const Pages=preload("res://view/hd/pages.gd")
var identity=HdAssets.stamp
var pages=[]
var page_maps={}    # colour page -> print map
var rows=[]
var cells=[]        # one for each row
var blank=null      # the stand-ins' page

func read(path,partial)->bool:
    pages=[]
    page_maps={}
    var found=Pages.read(path,identity)
    if found.is_empty():return false
    for pair in found[0]:
        pages.append(pair[0])
        page_maps[pair[0]]=pair[1]
    for r in found[1]:
        if not r is Array or r.size()!=5 or not r[0] is String or not r[1] is int:return false
        if not r[2] is Rect2 or not r[3] is Vector4 or not r[4] is Vector2:return false
        if r[1]>=pages.size() or r[1]<(-1 if partial else 0):return false
        if r[1]>=0 and not Rect2(Vector2.ZERO,pages[r[1]].get_size()).encloses(r[2]):return false
    rows=found[1]
    return true

func restore(stage,path)->bool:
    if not read(path,true):return false
    for r in rows:
        if not stage.keys.has(r[0].get_slice("@",0)):return false
    stage.maps=page_maps
    var empty=Image.create_empty(4,4,false,Image.FORMAT_RGBA8)
    blank=ImageTexture.create_from_image(empty)
    stage.maps[blank]=ImageTexture.create_from_image(empty)
    for r in rows:
        var cell=AtlasTexture.new()
        cell.atlas=pages[r[1]] if r[1]>=0 else blank
        cell.region=r[2]
        cell.filter_clip=true
        cells.append(cell)
        stage.margins[cell]=r[3]
        stage.bind_cell(r[0].split("@",true,1),r[4],cell)
    return true
