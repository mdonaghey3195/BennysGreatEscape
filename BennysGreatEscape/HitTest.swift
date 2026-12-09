//
//  HitTest.swift
//  Benny's Great Escape
//
//  The geometry behind a hit: whether two convex outlines overlap, and by how
//  much they miss or overlap. Shared by the game's hit check and the Hitbox Lab,
//  so the lab measures with exactly what the game decides with — and by
//  `GameScene.clearanceWindow`, which sizes the jump obstacles with it.
//
//  Every outline here is convex and counter-clockwise, as `HitShapes` and
//  `corners(of:)` give them.
//

import CoreGraphics

enum HitTest {

    /// A rectangle's corners, counter-clockwise from the bottom left.
    static func corners(of rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
    }

    static func moved(_ outline: [CGPoint], by offset: CGPoint) -> [CGPoint] {
        outline.map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) }
    }

    /// Whether two outlines overlap. Touching along an edge does not count.
    static func overlaps(_ a: [CGPoint], _ b: [CGPoint]) -> Bool {
        max(axisGap(a, b), axisGap(b, a)) < 0
    }

    /// Whether an outline overlaps a disc.
    static func overlaps(_ outline: [CGPoint], disc centre: CGPoint, radius: CGFloat) -> Bool {
        separation(outline, disc: centre, radius: radius) < 0
    }

    /// The gap between two outlines when positive; how deep they overlap when
    /// negative.
    ///
    /// Separating axes: two convex shapes miss each other exactly when some side
    /// of one has the whole of the other in front of it. Overlapping, the
    /// shallowest such side gives the depth. Apart, the gap is measured corner
    /// to side, which is the true distance rather than the axis's lower bound.
    static func separation(_ a: [CGPoint], _ b: [CGPoint]) -> CGFloat {
        let axis = max(axisGap(a, b), axisGap(b, a))
        guard axis > 0 else { return axis }
        var gap = CGFloat.greatestFiniteMagnitude
        for p in a { gap = min(gap, distance(from: p, to: b)) }
        for p in b { gap = min(gap, distance(from: p, to: a)) }
        return gap
    }

    /// The gap between an outline and a disc, negative when they overlap.
    static func separation(_ outline: [CGPoint], disc centre: CGPoint, radius: CGFloat) -> CGFloat {
        let edge = distance(from: centre, to: outline)
        return contains(outline, centre) ? -edge - radius : edge - radius
    }

    static func contains(_ outline: [CGPoint], _ point: CGPoint) -> Bool {
        for i in outline.indices {
            let a = outline[i], b = outline[(i + 1) % outline.count]
            if (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) < 0 { return false }
        }
        return true
    }

    // MARK: One shape going past another

    /// Every gap from `b` to `a` at which the two overlap: the outline of all
    /// the differences `p - q`, `p` in `a` and `q` in `b`. With `a` raised by
    /// `y` and `b` moved `s` along, they overlap exactly when `(s, -y)` lies
    /// inside it — which turns "where along the ground does this obstacle
    /// touch him, at this height" into one horizontal line across one outline.
    static func difference(_ a: [CGPoint], _ b: [CGPoint]) -> [CGPoint] {
        var points: [CGPoint] = []
        points.reserveCapacity(a.count * b.count)
        for p in a {
            for q in b { points.append(CGPoint(x: p.x - q.x, y: p.y - q.y)) }
        }
        return hull(points)
    }

    /// Where the line at height `y` crosses `outline`: its left and right ends,
    /// or nil where the line misses it.
    static func chord(of outline: [CGPoint], at y: CGFloat) -> (lower: CGFloat, upper: CGFloat)? {
        var lower = CGFloat.greatestFiniteMagnitude, upper = -CGFloat.greatestFiniteMagnitude
        for i in outline.indices {
            let p = outline[i], q = outline[(i + 1) % outline.count]
            guard min(p.y, q.y) <= y, max(p.y, q.y) >= y else { continue }
            if p.y == q.y {
                lower = min(lower, p.x, q.x)
                upper = max(upper, p.x, q.x)
            } else {
                let x = p.x + (y - p.y) * (q.x - p.x) / (q.y - p.y)
                lower = min(lower, x)
                upper = max(upper, x)
            }
        }
        return lower <= upper ? (lower, upper) : nil
    }

    /// The same for `outline` grown by `radius` all round, which is what a disc
    /// makes of it: every point within `radius` of the outline.
    ///
    /// The grown shape's edge is the outline's sides pushed out by `radius` and
    /// arcs round its corners, and each of those lies inside the shape, so the
    /// furthest crossings among them are the ends of the line through it.
    static func chord(of outline: [CGPoint], grownBy radius: CGFloat, at y: CGFloat)
        -> (lower: CGFloat, upper: CGFloat)? {
        var lower = CGFloat.greatestFiniteMagnitude, upper = -CGFloat.greatestFiniteMagnitude
        for i in outline.indices {
            let p = outline[i], q = outline[(i + 1) % outline.count]
            let dy = y - p.y
            if abs(dy) <= radius {
                let half = (radius * radius - dy * dy).squareRoot()
                lower = min(lower, p.x - half)
                upper = max(upper, p.x + half)
            }
            let ex = q.x - p.x, ey = q.y - p.y
            let length = (ex * ex + ey * ey).squareRoot()
            guard length > 0 else { continue }
            // Counter-clockwise, so the right-hand normal points outwards.
            let nx = ey / length * radius, ny = -ex / length * radius
            let a = CGPoint(x: p.x + nx, y: p.y + ny), b = CGPoint(x: q.x + nx, y: q.y + ny)
            guard min(a.y, b.y) <= y, max(a.y, b.y) >= y else { continue }
            if a.y == b.y {
                lower = min(lower, a.x, b.x)
                upper = max(upper, a.x, b.x)
            } else {
                let x = a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y)
                lower = min(lower, x)
                upper = max(upper, x)
            }
        }
        return lower <= upper ? (lower, upper) : nil
    }

    /// The convex outline round a set of points, counter-clockwise from the
    /// lowest-left, with no corner lying on a side.
    static func hull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
        guard sorted.count > 2 else { return sorted }
        func turn(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [CGPoint] = [], upper: [CGPoint] = []
        for p in sorted {
            while lower.count >= 2, turn(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
            lower.append(p)
        }
        for p in sorted.reversed() {
            while upper.count >= 2, turn(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// The widest gap any side of `a` opens in front of `b`: positive when that
    /// side separates them, otherwise minus the overlap along it.
    private static func axisGap(_ a: [CGPoint], _ b: [CGPoint]) -> CGFloat {
        var best = -CGFloat.greatestFiniteMagnitude
        for i in a.indices {
            let p = a[i], q = a[(i + 1) % a.count]
            let ex = q.x - p.x, ey = q.y - p.y
            let length = (ex * ex + ey * ey).squareRoot()
            guard length > 0 else { continue }
            // Counter-clockwise, so the right-hand normal points outwards.
            let nx = ey / length, ny = -ex / length
            var front = -CGFloat.greatestFiniteMagnitude
            for v in a { front = max(front, v.x * nx + v.y * ny) }
            var near = CGFloat.greatestFiniteMagnitude
            for v in b { near = min(near, v.x * nx + v.y * ny) }
            best = max(best, near - front)
        }
        return best
    }

    private static func distance(from point: CGPoint, to outline: [CGPoint]) -> CGFloat {
        var best = CGFloat.greatestFiniteMagnitude
        for i in outline.indices {
            let a = outline[i], b = outline[(i + 1) % outline.count]
            let abx = b.x - a.x, aby = b.y - a.y
            let length2 = abx * abx + aby * aby
            let t = length2 > 0
                ? min(max(((point.x - a.x) * abx + (point.y - a.y) * aby) / length2, 0), 1)
                : 0
            let dx = point.x - (a.x + t * abx), dy = point.y - (a.y + t * aby)
            best = min(best, (dx * dx + dy * dy).squareRoot())
        }
        return best
    }
}
