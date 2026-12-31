extends SceneTree
# The bench art with a kit map. Six seated players in white stay in the right half
# of the sheet. The left half, which held the same men in orange, becomes their
# map: R the part, G the light on it, B its height on the jersey as in the
# players' print maps. The game dyes the parts in the colors of any team.
#   godot --headless --path . --script tools/pack-bench.gd -- <bench.png> <out.png>
enum Part { NONE, TORSO, SLEEVE, SOCK, HELMET, PANTS, GLOVE, TRIM }
const HALF := 724
# The outlines below are three times the size of the art, from each row's top.
const ZOOM := 3.0
const ROWS := [0, 372, 714]
const HEIGHTS := [0, 375, 719, 1086]
const LEFT := [767, 1117]
const WIDTH := 262
# Heights on the jersey: the shoulder, and the stripes of the hem, arm and sock.
const SHOULDER := -.2
const HEM := 1.19
const ARM := 1.46
const SHIN := .5
const GROWTH := 1.12

# The six men, row by row. For each the outlines of his parts, then the four corners of every stripe
# (first the edge nearer to the shoulder or knee), then the height of the shoulder.
const MEN := [
    [{
        helmet = [[350,20, 580,20, 580,110, 500,115, 505,200, 470,200, 430,150, 430,205, 355,205]],
        glove = [[512,535, 545,490, 620,487, 690,500, 690,610, 655,640, 560,630, 476,614]],
        pants = [[240,600, 480,600, 560,628, 670,640, 655,680, 520,700, 505,785, 240,785]],
        boots = [[480,870, 508,870, 512,925, 560,950, 612,950, 612,890, 650,890, 700,900, 800,930, 800,1100, 480,1100]],
        sock = [[505,598, 780,598, 780,960, 495,960, 495,640]],
        sleeve = [[388,240, 430,250, 490,330, 462,380, 462,497, 326,545, 316,430, 285,350, 300,310, 345,258], [515,265, 570,330, 565,370, 520,350]],
        arm = [[326,543, 450,494, 470,530, 378,613]],
        hem = [[237,590, 345,582, 362,602, 240,620]],
        shin = [[500,800, 636,800, 625,882, 507,882], [648,754, 738,754, 720,826, 648,826]],
    }, 240], [{
        helmet = [[1415,30, 1645,30, 1635,108, 1565,120, 1565,205, 1535,200, 1495,150, 1492,212, 1415,200]],
        glove = [[1590,535, 1610,500, 1690,487, 1760,500, 1760,600, 1730,640, 1620,612, 1558,614, 1580,570]],
        pants = [[1300,600, 1570,608, 1640,625, 1730,635, 1725,690, 1590,700, 1580,785, 1300,785]],
        boots = [[1570,870, 1582,920, 1625,945, 1680,945, 1685,890, 1715,890, 1775,895, 1870,930, 1870,1100, 1550,1100]],
        sock = [[1560,612, 1735,612, 1745,588, 1830,588, 1830,960, 1560,960]],
        sleeve = [[1455,235, 1500,262, 1560,340, 1530,385, 1535,498, 1406,552, 1385,470, 1335,350, 1360,300, 1400,260], [1580,265, 1630,330, 1628,375, 1582,350]],
        arm = [[1406,552, 1528,498, 1545,530, 1445,614]],
        hem = [[1290,598, 1418,584, 1420,600, 1288,632]],
        shin = [[1576,766, 1710,766, 1706,845, 1578,845], [1714,734, 1809,732, 1799,808, 1714,808]],
    }, 240],
    [{
        helmet = [[505,45, 730,45, 725,140, 660,150, 655,165, 640,205, 610,160, 570,165, 565,210, 505,195]],
        glove = [[505,480, 520,450, 600,430, 680,425, 740,450, 740,520, 700,578, 610,560, 560,545, 485,530]],
        pants = [[170,500, 340,535, 560,545, 615,560, 685,575, 660,620, 620,590, 470,600, 462,705, 170,705]],
        boots = [[440,790, 458,845, 500,870, 565,872, 585,815, 595,750, 612,750, 618,812, 712,826, 800,870, 800,1030, 430,1030]],
        sock = [[450,540, 640,540, 700,530, 780,530, 780,880, 450,880]],
        sleeve = [[400,215, 485,198, 550,240, 575,310, 530,380, 470,445, 305,445, 310,400, 345,310, 330,285], [640,295, 668,292, 668,350, 625,350]],
        arm = [[303,443, 457,440, 464,470, 322,534]],
        hem = [[176,462, 288,472, 310,492, 176,502]],
        shin = [[453,716, 599,726, 587,804, 455,796], [608,701, 749,698, 735,770, 608,768]],
    }, 210], [{
        helmet = [[1545,45, 1775,45, 1770,145, 1690,150, 1688,195, 1655,190, 1615,160, 1608,210, 1545,195]],
        glove = [[1580,480, 1590,455, 1640,435, 1720,425, 1795,450, 1795,520, 1760,575, 1700,565, 1600,535, 1560,525]],
        pants = [[1225,500, 1400,530, 1560,528, 1640,545, 1735,575, 1720,620, 1690,590, 1545,600, 1545,705, 1225,705]],
        boots = [[1535,800, 1555,845, 1590,868, 1650,872, 1668,830, 1680,800, 1775,815, 1860,850, 1860,1020, 1530,1020]],
        sock = [[1515,540, 1700,540, 1775,525, 1830,525, 1830,880, 1515,880]],
        sleeve = [[1460,215, 1545,197, 1610,240, 1630,320, 1590,385, 1535,447, 1372,452, 1378,410, 1415,310, 1395,285], [1690,290, 1718,290, 1716,350, 1660,360]],
        arm = [[1370,450, 1522,443, 1532,470, 1392,535]],
        hem = [[1228,466, 1345,472, 1370,490, 1228,504]],
        shin = [[1538,698, 1686,704, 1680,782, 1543,774], [1698,682, 1805,678, 1797,750, 1698,750]],
    }, 210],
    [{
        helmet = [[300,95, 520,95, 515,175, 450,185, 445,260, 415,250, 375,215, 370,280, 300,265]],
        glove = [[580,30, 745,30, 745,150, 695,238, 600,195, 600,150], [505,600, 520,585, 600,565, 700,575, 710,620, 690,700, 600,690, 530,685, 465,680, 495,620]],
        pants = [[190,660, 330,660, 360,690, 470,683, 560,690, 690,700, 650,740, 620,700, 500,730, 485,855, 190,855]],
        boots = [[465,905, 492,915, 500,965, 540,988, 590,988, 605,920, 640,915, 720,925, 810,960, 810,1116, 465,1116]],
        sock = [[480,685, 690,685, 700,630, 775,630, 775,1000, 480,1000]],
        sleeve = [[330,322, 390,335, 475,420, 440,470, 430,555, 290,620, 270,540, 215,440, 240,380, 280,340], [480,340, 530,280, 560,290, 592,400, 520,435, 490,420]],
        arm = [[288,620, 425,551, 457,585, 350,690], [553,258, 594,402, 655,342, 578,247]],
        hem = [[180,658, 305,644, 320,665, 186,694]],
        shin = [[483,856, 630,850, 615,932, 486,932], [646,790, 752,780, 740,858, 646,858]],
    }, 325], [{
        helmet = [[1365,105, 1580,105, 1575,180, 1515,185, 1512,265, 1480,250, 1445,215, 1440,295, 1365,270]],
        glove = [[1650,40, 1810,40, 1810,150, 1755,240, 1660,200, 1662,140], [1560,605, 1580,590, 1680,570, 1760,585, 1760,640, 1735,705, 1640,690, 1590,682, 1530,680, 1552,620]],
        pants = [[1255,660, 1390,660, 1430,695, 1530,684, 1600,688, 1730,705, 1715,740, 1690,700, 1560,730, 1562,855, 1255,855]],
        boots = [[1540,910, 1562,920, 1570,965, 1610,988, 1660,985, 1672,920, 1775,925, 1860,960, 1860,1116, 1535,1116]],
        sock = [[1545,686, 1735,700, 1750,635, 1825,635, 1825,1000, 1545,1000]],
        sleeve = [[1400,330, 1460,345, 1545,430, 1510,480, 1495,565, 1358,640, 1330,560, 1290,440, 1310,390, 1350,345], [1560,335, 1610,285, 1630,285, 1656,400, 1590,435, 1555,420]],
        arm = [[1356,640, 1490,566, 1510,595, 1418,694], [1618,262, 1656,402, 1714,340, 1640,241]],
        hem = [[1246,680, 1370,653, 1387,668, 1250,706]],
        shin = [[1558,846, 1698,853, 1687,927, 1558,924], [1706,796, 1802,786, 1792,864, 1706,864]],
    }, 330],
]

func _init():
    var a := OS.get_cmdline_user_args()
    var art := Image.load_from_file(a[0])
    if a.size() != 2 or art == null or art.get_size() != Vector2i(1448, 1086):
        printerr("Expected the 1448 x 1086 bench sheet and an output file")
        quit(1)
        return
    art.convert(Image.FORMAT_RGBA8)
    var out := Image.create(1448, 1086, false, Image.FORMAT_RGBA8)
    out.blit_rect(art, Rect2i(HALF, 0, HALF, 1086), Vector2i(HALF, 0))
    out.fill_rect(Rect2i(0, 0, HALF, 1086), Color(0, 0, 0, 1))
    var counts := [0, 0, 0, 0, 0, 0, 0, 0]
    for man in 6:
        var outlines := {}
        for name in MEN[man][0]:
            outlines[name] = MEN[man][0][name].map(points)
            if name in ["arm", "hem", "shin"]:
                outlines[name] = outlines[name].map(grown)
        var row := man / 2
        for y in range(HEIGHTS[row], HEIGHTS[row + 1]):
            for x in range(LEFT[man % 2], LEFT[man % 2] + WIDTH):
                var c := art.get_pixel(x, y)
                if c.a < .02:
                    continue
                var spot := Vector2(x - HALF + .5, y - ROWS[row] + .5) * ZOOM
                var mark := part_at(spot, c, outlines, MEN[man][1])
                counts[mark[0]] += 1
                out.set_pixel(x - HALF, y, Color(mark[0] * 16 / 255., mark[1], clampf((mark[2] + .5) / 2.5, 0, 1), 1))
    out.save_png(a[1])
    print("BENCH pixels per part ", counts)
    quit(0 if counts.min() > 0 else 1)

func points(flat: Array) -> PackedVector2Array:
    var shape := PackedVector2Array()
    for i in range(0, flat.size(), 2):
        shape.append(Vector2(flat[i], flat[i + 1]))
    return shape

## A stripe with some cloth around it, where the old paint fades out.
func grown(shape: PackedVector2Array) -> PackedVector2Array:
    var middle := (shape[0] + shape[1] + shape[2] + shape[3]) / 4
    for i in 4:
        shape[i] = middle + (shape[i] - middle) * GROWTH
    return shape

func inside(spot: Vector2, shapes: Array) -> bool:
    return shapes.any(func(shape): return Geometry2D.is_point_in_polygon(spot, shape))

## The place across a stripe, whose art runs from -1.15 to 1.15, or INF outside it.
func across(spot: Vector2, shapes: Array) -> float:
    for q in shapes:
        if Geometry2D.is_point_in_polygon(spot, q):
            var near := absf((q[1] - q[0]).normalized().cross(spot - q[0]))
            var far := absf((q[2] - q[3]).normalized().cross(spot - q[3]))
            return 1.15 * GROWTH * (near - far) / maxf(near + far, .001)
    return INF

## [part, light, height]
func part_at(spot: Vector2, c: Color, at: Dictionary, top: float) -> Array:
    var value := maxf(c.r, maxf(c.g, c.b))
    var warm := c.r - c.b
    var none := [Part.NONE, 0., 0.]
    if inside(spot, at.boots):
        return none
    # Every stripe gets even light: the paint of the old one is not a shadow.
    var x := across(spot, at.arm)
    if x != INF:
        return [Part.SLEEVE, .86, ARM + x / 4.]
    x = across(spot, at.hem)
    if x != INF:
        return [Part.TORSO, .80, HEM + x / 6.]
    x = across(spot, at.shin)
    if x != INF and c.g - c.b < .09:
        return [Part.SOCK, .84, SHIN + x / 5.]
    # Wood, skin and hair.
    var red := c.r - c.g > .22 and absf(c.g - c.b) < .09 and c.g < .32
    if warm > .10 and not red:
        return none
    if inside(spot, at.helmet):
        return [Part.HELMET, value / .86, 0.] if value > .36 else none
    if inside(spot, at.glove):
        return [Part.GLOVE, clampf(.30 + value * 2.3, 0, 1), 0.] if value < .55 else none
    if value < .42 and not red and inside(spot, at.pants):
        return [Part.PANTS, clampf(.34 + value * 2.6, 0, 1), 0.]
    if red and beyond(spot, at.arm):
        return [Part.SLEEVE, .84, ARM + .4]
    if red:
        return [Part.TRIM, clampf(value * 1.4, 0, 1), 0.]
    if value < .34:
        return none
    if inside(spot, at.sock):
        return [Part.SOCK, value / .88, SHIN + 1.]
    var arm_y: float = at.arm[0][0].lerp(at.arm[0][1], .5).y
    var hem_y: float = at.hem[0][0].lerp(at.hem[0][2], .5).y
    if inside(spot, at.sleeve):
        # The raised arm has its own stripe. All of it is upper arm.
        var low := inverse_lerp(top, arm_y, spot.y)
        return [Part.SLEEVE, value / .88, lerpf(SHOULDER, ARM - .29, clampf(low, 0, 1))]
    if beyond(spot, at.arm):
        return [Part.SLEEVE, value / .88, ARM + .4]
    return [Part.TORSO, value / .88, remap(spot.y, top, hem_y, SHOULDER, HEM)]

## Past a stripe of the arm, towards the glove.
func beyond(spot: Vector2, shapes: Array) -> bool:
    for q in shapes:
        var line: Vector2 = q[2] - q[3]
        var along: float = (spot - q[3]).dot(line) / line.length_squared()
        var away: Vector2 = spot - q[3] - line * along
        var out: Vector2 = (q[3] + q[2] - q[0] - q[1]) * .5
        if along > -.25 and along < 1.35 and away.dot(out) > 0 and away.length() < 130:
            return true
    return false
