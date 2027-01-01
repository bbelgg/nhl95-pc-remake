// Makes the painted face of an HD player from a photo: see tools/faces.sh.
//
// With --pack the folder is faces/ of that roster pack, and the names are those of its teams.
// private/faces/faces.json   by the player's full name in small letters: the picture, skin and hair
// private/faces/<name>-photo.png   the photo itself, cut to the goal card
// private/faces/<name>.png   his face from the front, on the head of tools/live/model.py: SIDE rink
//                    units each way round MIDDLE, with the eyes and the mouth where the model
//                    has them. Clear where the head shows its plain skin.
import AppKit
import Vision
import simd

typealias Color = SIMD3<Double>

let SIZE = 128                              // pixels of the picture...
let SIDE = 4.8                              // ...and rink units: as in live.gdshader
let MIDDLE = CGPoint(x: 0, y: -1.5)
let EYES = CGPoint(x: 0.80, y: -0.62)       // the model's
let MOUTH = -2.35
let TURNED = 30.0                           // degrees: a face turned farther has only one half to show. Such a photo, or a small one, is for the goal card only
let LIFT = 2.4
let SKIN = Color(0.975, 0.745, 0.585)       // of everybody without a photo, in live.gdshader...
let USUAL = Color(0.80, 0.61, 0.52)         // ...and what light skin measures in a well lit photo
// Where a beard grows, how much at each place: under the nose, on the chin, along the jaw
let BEARD: [(CGPoint) -> Double] = [
    { smooth(1.00, 0.55, abs($0.x)) * smooth(-1.66, -1.80, $0.y + 0.22 * abs($0.x)) * smooth(-2.28, -2.14, $0.y + 0.10 * abs($0.x)) },
    { smooth(0.95, 0.70, abs($0.x)) * smooth(-2.50, -2.66, $0.y) },
    { smooth(0.80, 1.05, abs($0.x)) * smooth(-1.45, -2.30, $0.y) }]
// The average and the spread of 92 photos (measure), in distances between the eyes: how wide the face is,
// the jaw against that, eyes to chin, an eye's width and height, how high a brow is and how it slopes outwards.
let USUALS = [(2.210, 0.085), (0.868, 0.046), (1.934, 0.102), (0.414, 0.011), (0.118, 0.019), (0.200, 0.035), (-0.074, 0.075)]
let SMALL = 24.0                            // pixels between the eyes: under this a face is only blocks...
let LEAST = 26.0                            // the width of a face: under this it is nothing even on the goal card
let TINT = 0.35                             // how much of the colors of the photo's shadows is kept
var CARD = CGSize(width: 480, height: 528)  // the portrait: the shape is PORTRAIT in view/hd/goal.gd
var FOLDER = "private/faces"

func fail(_ why: String) -> Never {
    FileHandle.standardError.write((why + "\n").data(using: .utf8)!)
    exit(1)
}

// --- the rosters -----------------------------------------------------------------------

/// The full names in every roster of the game (KEY.DB: records of 52 bytes)
func rosterNames() -> [String] {
    var files = ["assets/original_gamefiles/KEY.DB"]
    for set in (try? FileManager.default.contentsOfDirectory(atPath: "private/packs")) ?? [] {
        files.append("private/packs/\(set)/key.db")
    }
    var names = Set<String>()
    for file in files {
        guard let data = FileManager.default.contents(atPath: file) else { continue }
        let bytes = [UInt8](data)
        func text(_ at: Int) -> String {
            String(bytes: bytes[at..<at + 16].prefix { $0 != 0 }, encoding: .isoLatin1) ?? ""
        }
        for at in stride(from: 0, to: bytes.count - 51, by: 52) {
            let name = text(at + 3) + " " + text(at + 19)
            if name.count > 1 { names.insert(name) }
        }
    }
    return names.sorted()
}

/// The skaters of a roster pack -> the codes of their teams
func packNames(_ pack: String) -> [String: [String]] {
    let read = { (file: String) in [UInt8](FileManager.default.contents(atPath: pack + "/" + file) ?? Data()) }
    let teams = read("teams.db"), keys = read("key.db")
    guard let info = try? JSONSerialization.jsonObject(with: Data(read("pack.json"))) as? [String: Any],
          let rows = info["teams"] as? [[String: Any]], teams.count == rows.count * 0x2e8 else { fail("\(pack) is not a roster pack.") }
    var names: [String: [String]] = [:]
    for (t, row) in rows.enumerated() {
        for slot in 0..<25 {
            let from = t * 0x2e8 + 0x4c + slot * 4
            let key = Int(Int32(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(teams[from + $1]) << UInt32($1 * 8) }))
            if key < 0 || key + 52 > keys.count { continue }
            let text = { (at: Int) in String(bytes: keys[at..<at + 16].prefix { $0 != 0 }, encoding: .isoLatin1) ?? "" }
            names[text(key + 3) + " " + text(key + 19), default: []].append(row["code"] as? String ?? "?")
        }
    }
    return names
}

/// The pack's folder: a path, or the ID of one that the project has or the game has installed
func packFolder(_ pack: String) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let places = [pack, "private/packs/" + pack, home + "/Library/Application Support/Godot/app_userdata/NHL Hockey/packs/" + pack]
    guard let found = places.first(where: { FileManager.default.fileExists(atPath: $0 + "/pack.json") }) else { fail("No roster pack \(pack) is installed.") }
    return found
}

/// The name as the roster has it
func known(_ name: String) -> String {
    if let pack {
        // "Greg Adams (NJ)": only the one of that team, where two men share a name
        let part = name.split(separator: "(").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " )")) }
        let all = packNames(pack)
        guard let whole = part.first, let same = all.first(where: { $0.key.lowercased() == whole.lowercased() }) else {
            let last = " " + (part.first ?? "").lowercased().split(separator: " ").last.map(String.init)!
            let near = all.keys.filter { $0.lowercased().hasSuffix(last) }.sorted()
            fail("\(name) is no skater of the pack." + (near.isEmpty ? "" : " Did you mean \(near.joined(separator: ", "))?"))
        }
        if part.count > 1 {
            guard let code = same.value.first(where: { $0.lowercased() == part[1].lowercased() }) else { fail("\(same.key) is in \(same.value.joined(separator: ", ")), not in \(part[1]).") }
            return same.value.count > 1 ? "\(same.key) (\(code))" : same.key
        }
        if same.value.count > 1 {
            print("\(same.key) is in \(same.value.joined(separator: " and ")): both have this face. If they are two men, write \"\(same.key) (\(same.value[0]))\".")
        }
        return same.key
    }
    let all = rosterNames()
    if all.isEmpty { fail("No rosters found: assets/original_gamefiles/KEY.DB is missing.") }
    if let same = all.first(where: { $0.lowercased() == name.lowercased() }) { return same }
    let last = name.lowercased().split(separator: " ").last.map(String.init) ?? ""
    let near = all.filter { $0.lowercased().hasSuffix(" " + last) }
    fail("\(name) is in none of the rosters." + (near.isEmpty ? "" : " Did you mean \(near.joined(separator: ", "))?"))
}

// --- pictures --------------------------------------------------------------------------

struct Picture {
    var pixels: [Color]
    let n: Int
    init(_ n: Int, _ color: Color = .zero) { self.n = n; pixels = Array(repeating: color, count: n * n) }
    subscript(x: Int, y: Int) -> Color {
        get { pixels[min(max(y, 0), n - 1) * n + min(max(x, 0), n - 1)] }
        set { pixels[y * n + x] = newValue }
    }
}

func light(_ c: Color) -> Double { c.x * 0.30 + c.y * 0.59 + c.z * 0.11 }
/// A pixel's place on the head, y up
func place(_ x: Int, _ y: Int) -> CGPoint {
    let unit = SIDE / Double(SIZE)
    return CGPoint(x: MIDDLE.x + (Double(x) + 0.5) * unit - SIDE / 2, y: MIDDLE.y + SIDE / 2 - (Double(y) + 0.5) * unit)
}
/// The pixel at a place on the head
func at(_ p: CGPoint) -> Int {
    let unit = SIDE / Double(SIZE)
    let x = Int((p.x - MIDDLE.x + SIDE / 2) / unit), y = Int((MIDDLE.y + SIDE / 2 - p.y) / unit)
    return min(max(y, 0), SIZE - 1) * SIZE + min(max(x, 0), SIZE - 1)
}
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}
func middle(_ list: [Color]) -> Color {
    if list.isEmpty { return .zero }        // nothing of a turned face is there
    let sorted = list.sorted { light($0) < light($1) }
    let part = sorted[(sorted.count * 2 / 5)..<max(sorted.count * 3 / 5, sorted.count * 2 / 5 + 1)]
    return part.reduce(.zero, +) / Double(part.count)
}
func hex(_ c: Color) -> String {
    "#" + [c.x, c.y, c.z].map { String(format: "%02x", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
}
func color(_ text: String) -> Color {
    let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
    guard digits.count == 6, let v = Int(digits, radix: 16) else { fail("\(text) is not a color like #3a2414.") }
    return Color(Double(v >> 16 & 255), Double(v >> 8 & 255), Double(v & 255)) / 255
}

struct Found {
    var picture: Picture
    var above: Picture          // the same, LIFT higher: his hair
    var jaw: [CGPoint]          // on the head, ear to ear
    var portrait: CGImage       // the photo itself, his head and hair, for the goal card
    var brows: Double           // how high on the head
    var ways: [Double]          // his proportions, in the order of USUALS
    var poor: Bool              // turned or small
}

/// The face of the photo, level, on the head
func find(_ path: String) -> Found {
    guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fail("\(path) is not a picture.") }
    let finder = VNDetectFaceRectanglesRequest()
    finder.revision = VNDetectFaceRectanglesRequestRevision3
    try? VNImageRequestHandler(cgImage: image, options: [:]).perform([finder])
    let request = VNDetectFaceLandmarksRequest()
    do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch { fail("\(path): \(error.localizedDescription)") }
    // The largest, if there are more in the picture.
    let seen = finder.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width })
    // The two do not always find the same men: a spectator behind him must not take his place.
    let same = request.results?.filter { one in seen.map { one.boundingBox.intersects($0.boundingBox) } ?? true }
    guard let face = same?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) ?? seen else { fail("No face found in \(path).") }
    // The landmarks' own angle comes in steps of 45 degrees; the newer finder has it finer.
    let turned = abs(((seen?.yaw ?? face.yaw)?.doubleValue ?? 0) * 180 / .pi)
    let size = CGSize(width: image.width, height: image.height)
    func center(_ region: VNFaceLandmarkRegion2D) -> CGPoint {
        let points = region.pointsInImage(imageSize: size)
        let sum = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / CGFloat(points.count), y: sum.y / CGFloat(points.count))
    }
    let marks = face.landmarks
    // Where they usually are in the box round a face, for one in which they cannot be found: he has the goal card only.
    let frame = VNImageRectForNormalizedRect((seen ?? face).boundingBox, image.width, image.height)
    func usual(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: frame.minX + frame.width * x, y: frame.minY + frame.height * y) }
    var left = usual(0.29, 0.62), right = usual(0.71, 0.62), mouth = usual(0.5, 0.22), found = false
    var round = [(0.02, 0.6), (0.06, 0.3), (0.25, 0.06), (0.5, 0), (0.75, 0.06), (0.94, 0.3), (0.98, 0.6)].map { usual($0.0, $0.1) }
    if let one = marks?.leftPupil ?? marks?.leftEye, let two = marks?.rightPupil ?? marks?.rightEye, let lips = marks?.outerLips, let contour = marks?.faceContour,
       hypot(center(two).x - center(one).x, center(two).y - center(one).y) > frame.width * 0.2 {
        (left, right, mouth, found) = (center(one), center(two), center(lips), true)
        round = contour.pointsInImage(imageSize: size)
    }
    if left.x > right.x { swap(&left, &right) }
    let nose = CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
    let wide = hypot(right.x - left.x, right.y - left.y)
    let long = hypot(mouth.x - nose.x, mouth.y - nose.y)
    let poor = turned > TURNED || wide < SMALL || !found
    if frame.width < LEAST { fail("The face in \(path) is too small: \(Int(frame.width)) pixels wide, \(Int(LEAST)) at least.") }
    let unit = Double(SIZE) / SIDE
    var turn = CGAffineTransform(translationX: (SIDE / 2 - MIDDLE.x) * unit, y: (EYES.y - MIDDLE.y + SIDE / 2) * unit)
    turn = turn.scaledBy(x: 2 * EYES.x * unit / wide, y: (EYES.y - MOUTH) * unit / long)
    turn = turn.rotated(by: -atan2(right.y - left.y, right.x - left.x)).translatedBy(x: -nose.x, y: -nose.y)
    func view(_ lift: Double) -> Picture {
        let paper = CGContext(data: nil, width: SIZE, height: SIZE, bitsPerComponent: 8, bytesPerRow: SIZE * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paper.interpolationQuality = .high
        paper.translateBy(x: 0, y: -lift * unit)
        paper.concatenate(turn)
        paper.draw(image, in: CGRect(origin: .zero, size: size))
        let bytes = paper.data!.assumingMemoryBound(to: UInt8.self)
        var picture = Picture(SIZE)
        for i in 0..<SIZE * SIZE {
            picture.pixels[i] = Color(Double(bytes[i * 4]), Double(bytes[i * 4 + 1]), Double(bytes[i * 4 + 2])) / 255
        }
        return picture
    }
    // Level, with the distance between the eyes as the unit and the middle of the eyes at 0.
    let level = CGAffineTransform(scaleX: 1 / wide, y: 1 / wide).rotated(by: -atan2(right.y - left.y, right.x - left.x)).translatedBy(x: -nose.x, y: -nose.y)
    func box(_ region: VNFaceLandmarkRegion2D?) -> CGRect {
        let points = (region?.pointsInImage(imageSize: size) ?? []).map { $0.applying(level) }
        guard let x0 = points.map(\.x).min(), let x1 = points.map(\.x).max(), let y0 = points.map(\.y).min(), let y1 = points.map(\.y).max() else { return .zero }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
    let edge = round.map { $0.applying(level) }, open = [box(marks?.leftEye), box(marks?.rightEye)]
    let whole = edge.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    // How wide he is as high as his mouth: where the line of the jaw crosses it on each side.
    let deep = mouth.applying(level).y
    let sides = [edge.filter { $0.x < 0 }, edge.filter { $0.x > 0 }].map { $0.min { abs($0.y - deep) < abs($1.y - deep) }.map { abs($0.x) } ?? 0 }
    let arches = [marks?.leftEyebrow, marks?.rightEyebrow].map { box($0) }
    // Up to the outer end is more than 0.
    let tilts = [marks?.leftEyebrow, marks?.rightEyebrow].map { region -> Double in
        let points = (region?.pointsInImage(imageSize: size) ?? []).map { $0.applying(level) }.sorted { abs($0.x) < abs($1.x) }
        guard let inner = points.first, let outer = points.last, abs(outer.x) - abs(inner.x) > 0.05 else { return 0 }
        return (outer.y - inner.y) / (abs(outer.x) - abs(inner.x))
    }
    let ways = [whole.width, (sides[0] + sides[1]) / max(whole.width, 0.1), -whole.minY,
                (open[0].width + open[1].width) / 2, (open[0].height + open[1].height) / 2,
                (arches[0].midY + arches[1].midY) / 2, (tilts[0] + tilts[1]) / 2]
    let jaw = round.map { p -> CGPoint in
        let q = p.applying(turn)
        return CGPoint(x: q.x / unit + MIDDLE.x - SIDE / 2, y: q.y / unit + MIDDLE.y - SIDE / 2)
    }
    // His eyes in the middle, as much round them as the photo has.
    // A turned head is wider than the distance between its eyes tells.
    var across = min(max(whole.width * wide * 1.72, poor ? face.boundingBox.width * size.width * 1.6 : 0), size.width), high = across / CARD.width * CARD.height
    if high > size.height { high = size.height; across = high / CARD.height * CARD.width }
    let corner = CGPoint(x: min(max(nose.x - across / 2, 0), size.width - across), y: min(max(nose.y - high * 0.49, 0), size.height - high))
    let paper = CGContext(data: nil, width: Int(CARD.width), height: Int(CARD.height), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    paper.interpolationQuality = .high
    paper.scaleBy(x: CARD.width / across, y: CARD.height / high)
    paper.draw(image, in: CGRect(x: -corner.x, y: -corner.y, width: size.width, height: size.height))
    let portrait = paper.makeImage()!
    return Found(picture: view(0), above: view(LIFT), jaw: jaw, portrait: portrait, brows: EYES.y + ways[5] * wide * (EYES.y - MOUTH) / long, ways: ways, poor: poor)
}

/// How much of the photo shows at each pixel: inside the jaw, and up to where the helmet begins
func mask(_ jaw: [CGPoint]) -> [Double] {
    let path = CGMutablePath()
    path.addLines(between: jaw)
    path.addLine(to: CGPoint(x: jaw.last!.x, y: 1.2))
    path.addLine(to: CGPoint(x: jaw.first!.x, y: 1.2))
    path.closeSubpath()
    var hard = [Double](repeating: 0, count: SIZE * SIZE)
    for y in 0..<SIZE { for x in 0..<SIZE where path.contains(place(x, y)) { hard[y * SIZE + x] = 1 } }
    // Soft, and only inwards: the background never shows.
    let r = 5
    var soft = hard
    for y in 0..<SIZE { for x in 0..<SIZE {
        var sum = 0.0
        for v in -r...r { for u in -r...r {
            let p = min(max(y + v, 0), SIZE - 1) * SIZE + min(max(x + u, 0), SIZE - 1)
            sum += hard[p]
        } }
        soft[y * SIZE + x] = smooth(0.55, 1.0, sum / Double((2 * r + 1) * (2 * r + 1)))
    } }
    return soft
}

/// Flat patches with clean edges, as if painted (Kuwahara)
func paint(_ from: Picture, _ r: Int) -> Picture {
    var out = from
    for y in 0..<from.n { for x in 0..<from.n {
        var best = Double.infinity
        for (a, b) in [(-r, -r), (0, -r), (-r, 0), (0, 0)] {
            var sum = Color.zero, square = 0.0
            for v in b...b + r { for u in a...a + r {
                let c = from[x + u, y + v]
                sum += c
                square += light(c) * light(c)
            } }
            let count = Double((r + 1) * (r + 1))
            let mean = sum / count
            let spread = square / count - light(mean) * light(mean)
            if spread < best { best = spread; out[x, y] = mean }
        }
    } }
    return out
}

/// What is darker or lighter than the skin round it, more so: on the ice only that is left of a face
func sharpen(_ from: Picture) -> Picture {
    let r = 9
    var out = from
    for y in 0..<from.n { for x in 0..<from.n {
        var sum = Color.zero, count = 0.0
        for v in stride(from: -r, through: r, by: 3) { for u in stride(from: -r, through: r, by: 3) { sum += from[x + u, y + v]; count += 1 } }
        out[x, y] = simd_clamp(from[x, y] + (from[x, y] - sum / count) * 0.5, .zero, Color(repeating: 1.2))
    } }
    return out
}

func add(_ name: String, _ photo: String, _ skinColor: Color?, _ hairColor: Color?, _ beard: [Double], _ locks: Double) {
    let found = find(photo)
    var picture = found.picture
    let shown = mask(found.jaw)
    func pick(_ from: Picture, _ here: (CGPoint) -> Bool) -> [Color] {
        var list: [Color] = []
        for y in 0..<SIZE { for x in 0..<SIZE where here(place(x, y)) { list.append(from[x, y]) } }
        return list
    }
    // The light of the photo often falls from one side: even it out.
    let cheeks = [-1.0, 1.0].map { side in light(middle(pick(picture) { abs($0.x - side * 0.95) < 0.35 && abs($0.y + 1.35) < 0.30 })) }
    let slope = min(max((cheeks[1] - cheeks[0]) / (cheeks[1] + cheeks[0]) / 0.95, -0.4), 0.4)
    for y in 0..<SIZE { for x in 0..<SIZE { picture[x, y] /= 1 + slope * min(max(place(x, y).x, -1.6), 1.6) } }
    let skin = middle(pick(picture) { abs(abs($0.x) - 0.95) < 0.35 && abs($0.y + 1.35) < 0.30 })
    // Well above the forehead. A bald man has skin there.
    let hair = middle(pick(found.above) { abs($0.x) < 0.9 && $0.y + LIFT > 1.35 && $0.y + LIFT < 1.75 })
    // Photos are darker or lighter than one another: half of the difference to the usual is taken as his.
    var dye = Color.zero
    let shade = pow(max(light(skin), 0.02) / light(USUAL), 0.55)
    for i in 0..<3 {
        let tint = (skin[i] / max(light(skin), 0.02)) / (USUAL[i] / light(USUAL))
        dye[i] = min(SKIN[i] * shade * pow(max(tint, 0.1), 0.2), 1)
    }
    dye = skinColor ?? dye
    // His beard, painted as one clear shape.
    let growth = BEARD.enumerated().map { n, zone in middle(pick(picture) { p in zone(p) > 0.6 && shown[at(p)] > 0.9 }) }
    let grown = beard
    var hairs = Color.zero
    if let most = grown.indices.max(by: { grown[$0] < grown[$1] }) {
        for k in 0..<3 { hairs[k] = dye[k] * pow(min(growth[most][k] / max(skin[k], 0.02), 1), 1.7) * 0.45 + (hairColor ?? hair)[k] * 0.55 }
    }
    // Everything in the face as a part of his skin's light, a little stronger than in the photo.
    let flat = sharpen(paint(picture, 2))
    var bytes = [UInt8](repeating: 0, count: SIZE * SIZE * 4)
    for i in 0..<SIZE * SIZE {
        // Mostly how light it is: a photo's red shadows would look like a sunburn beside the other men.
        let p = place(i % SIZE, i / SIZE)
        // The photographer's shadow along the jaw would look like a beard.
        let side = max(smooth(0.90, 1.25, abs(p.x)) * smooth(-0.75, -1.05, p.y), smooth(-2.65, -2.85, p.y))
        let seen = light(flat.pixels[i]) / max(light(skin), 0.02), whole = seen + max(0.88 - seen, 0) * side
        // Soft shadows would only make him look unwashed: on the ice the whole face is 20 pixels.
        let strong = 1.5 - 1.0 * smooth(0.60, 0.85, whole)
        for k in 0..<3 {
            let part = whole + TINT * (1 - side) * (flat.pixels[i][k] / max(skin[k], 0.02) - seen)
            // What shines goes towards white, not yellow.
            let c = whole < 1 ? dye[k] * pow(min(max(part, 0), 1), strong) : dye[k] + (1 - dye[k]) * min((whole - 1) * 1.2, 0.6)
            var paint = c
            for (n, zone) in BEARD.enumerated() { paint += (hairs[k] - paint) * grown[n] * zone(p) }
            bytes[i * 4 + k] = UInt8((min(max(paint, 0), 1) * 255).rounded())
        }
        bytes[i * 4 + 3] = UInt8((shown[i] * 255).rounded())
    }
    // The brows: the darker half of what is where the model has them.
    let brows = pick(picture) { abs(abs($0.x) - 0.85) < 0.5 && abs($0.y - found.brows) < 0.30 }.sorted { light($0) < light($1) }
    let brow = middle(Array(brows.prefix(brows.count / 5)))
    // How far he is from the usual, in spreads; the game draws it larger than life. Last how dark his brows are.
    var look = found.ways.enumerated().map { n, v in min(max((v - USUALS[n].0) / USUALS[n].1, -2), 2) }
    // The drawn brows go where the photo has them: how much higher than the model's, and the slope.
    look[5] = min(max(found.brows + 0.015, -0.2), 0.45)
    look[6] = min(max(found.ways[6] * 0.7, -0.2), 0.2)
    look.append(smooth(0.80, 0.35, light(brow) / max(light(skin), 0.02)) * 2 - 1)
    // The ring round the pupil.
    let iris = middle(pick(picture) { p in let d = hypot(abs(p.x) - EYES.x, p.y - EYES.y); return d > 0.07 && d < 0.17 })
    let slug = name.lowercased().filter { !"()".contains($0) }.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
    try! FileManager.default.createDirectory(atPath: FOLDER, withIntermediateDirectories: true)
    // Only the best is drawn on the ice. Of a poor photo the game takes the goal card, his skin and his hair.
    if !found.poor { save(bytes, "\(FOLDER)/\(slug).png") }
    try! NSBitmapImageRep(cgImage: found.portrait).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(FOLDER)/\(slug)-photo.png"))
    alone()
    var book = load()
    book[name.lowercased()] = ["name": name, "file": "\(slug).png", "photo": "\(slug)-photo.png", "skin": hex(dye), "hair": hex(hairColor ?? hair), "brow": hex(brow), "iris": hex(iris),
                              "look": look.map { String(format: "%.2f", $0) }.joined(separator: " "), "locks": String(locks)]
    if found.poor {
        for part in ["file", "brow", "iris", "look"] { book[name.lowercased()]![part] = nil }
        try? FileManager.default.removeItem(atPath: "\(FOLDER)/\(slug).png")
    }
    store(book)
    print("\(name): skin \(hex(dye)), hair \(hex(hairColor ?? hair)), eyes \(hex(iris)), \(found.poor ? "for the goal card only" : "look " + book[name.lowercased()]!["look"]!), \(FOLDER)/\(slug).png")
}

func save(_ bytes: [UInt8], _ path: String) {
    let map = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: SIZE, pixelsHigh: SIZE, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bitmapFormat: .alphaNonpremultiplied, bytesPerRow: SIZE * 4, bitsPerPixel: 32)!
    for i in 0..<bytes.count { map.bitmapData![i] = bytes[i] }
    try! map.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

// --- the list ---------------------------------------------------------------------------

/// Several may make faces at the same time: the next one waits here until this program has ended.
func alone() {
    flock(open(FOLDER, O_RDONLY), LOCK_EX)
}

func load() -> [String: [String: String]] {
    guard let data = FileManager.default.contents(atPath: FOLDER + "/faces.json") else { return [:] }
    guard let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let faces = all["faces"] as? [String: [String: String]] else {
        fail("\(FOLDER)/faces.json is damaged. Nothing was changed.")
    }
    return faces
}

func store(_ faces: [String: [String: String]]) {
    let data = try! JSONSerialization.data(withJSONObject: ["version": 1, "faces": faces], options: [.prettyPrinted, .sortedKeys])
    try! data.write(to: URL(fileURLWithPath: FOLDER + "/faces.json"), options: .atomic)
}

var words = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let at = words.firstIndex(of: name) else { return nil }
    if at + 1 >= words.count { fail("\(name) needs a value.") }
    let value = words[at + 1]
    words.removeSubrange(at...at + 1)
    return value
}
// MARK: for tools/face-photos.py

/// Each picture's largest face: x, y, width, how far he looks aside and leans in degrees, quality
func look() {
    while let path = readLine() {
        autoreleasepool {
            guard let picture = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let faces = VNDetectFaceRectanglesRequest(), sharp = VNDetectFaceCaptureQualityRequest()
            try? VNImageRequestHandler(cgImage: picture).perform([faces, sharp])
            guard let face = faces.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return }
            let quality = sharp.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width })?.faceCaptureQuality ?? 0
            let box = face.boundingBox, wide = Double(picture.width), high = Double(picture.height)
            let numbers = [box.minX * wide, (1 - box.maxY) * high, box.width * wide, (face.yaw?.doubleValue ?? 0) * 57.3, (face.roll?.doubleValue ?? 0) * 57.3, Double(quality)]
            print(([path] + numbers.map { String(format: "%.2f", $0) }).joined(separator: "\t"))
        }
    }
}

/// What is printed on each picture, such as the name on a card
func read() {
    var paths: [String] = []
    while let path = readLine() { paths.append(path) }
    let turn = NSLock()
    DispatchQueue.concurrentPerform(iterations: paths.count) { n in
        let ask = VNRecognizeTextRequest()
        ask.usesLanguageCorrection = false
        try? VNImageRequestHandler(url: URL(fileURLWithPath: paths[n])).perform([ask])
        let words = (ask.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        turn.lock()
        print(paths[n] + "\t" + words.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " "))
        turn.unlock()
    }
}

/// The heads side by side with their names. Lines: path, x, y, width, name|more
func sheet(_ out: String) {
    var rows: [[String]] = []
    while let line = readLine() { rows.append(line.components(separatedBy: "\t")) }
    let across = 10, side = 150, high = side + 26, down = (rows.count + across - 1) / across
    guard let page = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: across * side, pixelsHigh: max(1, down) * high, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { fail("No sheet") }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: page)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: across * side, height: down * high).fill()
    for (i, row) in rows.enumerated() where row.count == 5 {
        let left = CGFloat(i % across * side), low = CGFloat((down - 1 - i / across) * high)
        if let picture = NSImage(contentsOfFile: row[0])?.cgImage(forProposedRect: nil, context: nil, hints: nil), let x = Double(row[1]), let y = Double(row[2]), let w = Double(row[3]) {
            let size = CGFloat(side) / (w * 2.1), top = y - w * 0.75
            NSGraphicsContext.saveGraphicsState()
            NSRect(x: left + 1, y: low + 26, width: CGFloat(side - 2), height: CGFloat(side)).clip()
            NSGraphicsContext.current!.cgContext.draw(picture, in: CGRect(x: left - (x - w * 0.55) * size, y: low + 26 + CGFloat(side) - (Double(picture.height) - top) * size,
                width: Double(picture.width) * size, height: Double(picture.height) * size))
            NSGraphicsContext.restoreGraphicsState()
        }
        for (k, text) in row[4].components(separatedBy: "|").enumerated() {
            (text as NSString).draw(at: NSPoint(x: left + 2, y: low + 12 - CGFloat(k) * 12), withAttributes: [.font: NSFont.systemFont(ofSize: 10)])
        }
    }
    guard let data = page.representation(using: .png, properties: [:]), (try? data.write(to: URL(fileURLWithPath: out))) != nil else { fail("\(out) could not be written") }
}

let pack = option("--pack").map(packFolder)
// A pack has hundreds of men, so their photos are as large as the card shows them on a usual screen.
if let pack { FOLDER = pack + "/faces"; CARD = CGSize(width: 260, height: 286) }
let skinColor = option("--skin").map(color), hairColor = option("--hair").map(color)
// Under the nose, on the chin, along the jaw. Not guessed from the photo: a shadow looks the same.
let beards = ["none": [0, 0, 0], "stubble": [0.20, 0.20, 0.20], "moustache": [0.88, 0, 0], "goatee": [0.88, 0.88, 0], "full": [0.88, 0.88, 0.88]]
let lengths = ["short": 0.0, "neck": 0.2, "long": 1.0]
guard let beard = beards[option("--beard") ?? "none"] else { fail("--beard is none, stubble, moustache, goatee or full.") }
guard let locks = lengths[option("--length") ?? "short"] else { fail("--length is short, neck or long: his hair below the helmet.") }
switch (words.first, words.count) {
case ("add", 3): add(known(words[1]), words[2], skinColor, hairColor, beard, locks)
case ("remove", 2):
    alone()
    var book = load()
    guard let gone = book.removeValue(forKey: words[1].lowercased()) else { fail("\(words[1]) has no face.") }
    for file in [gone["file"], gone["photo"]] { if let file { try? FileManager.default.removeItem(atPath: "\(FOLDER)/\(file)") } }
    store(book)
case ("measure", 2...):
    // For USUALS: the photos' average and spread
    let all = words.dropFirst().map { find($0).ways }
    for k in 0..<all[0].count {
        let mean = all.map { $0[k] }.reduce(0, +) / Double(all.count)
        print(String(format: "(%.3f, %.3f)", mean, sqrt(all.map { pow($0[k] - mean, 2) }.reduce(0, +) / Double(all.count))))
    }
case ("names", 1):
    if let pack {
        // By team. A name that two teams have is marked in both: it may be two men, or one who moved.
        let men = packNames(pack).flatMap { name, codes in codes.map { ($0, name, codes.count) } }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        for (code, name, count) in men { print("\(name) (\(code))" + (count > 1 ? "  also in another team" : "")) }
    } else { rosterNames().forEach { print($0) } }
case ("look", 1): look()
case ("read", 1): read()
case ("sheet", 2): sheet(words[1])
case ("list", 1): for face in load().values.sorted(by: { $0["name"]! < $1["name"]! }) { print(face["name"]!, face["skin"]!, face["hair"]!) }
default: fail("Use: tools/faces.sh add \"First Last\" photo.png [--skin '#e8b793'] [--hair '#3a2414'] [--beard none|stubble|moustache|goatee|full] [--length short|neck|long], remove \"First Last\", or list. With --pack ID: the faces of that roster pack")
}
