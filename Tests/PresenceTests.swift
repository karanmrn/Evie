import AppKit

@main struct PresenceTests {
  static func main() {
    let main = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let usable = CGRect(x: 0, y: 60, width: 1000, height: 714)
    let left = CGRect(x: -900, y: -200, width: 900, height: 800)
    let above = CGRect(x: 0, y: 800, width: 800, height: 600)
    let displays = [(main, usable), (left, left), (above, above)]
    func place(_ x: CGFloat, _ y: CGFloat, from current: CGRect? = nil) -> CGRect {
      PresencePlacement.frame(at: CGPoint(x: x, y: y), displays: displays, current: current)!
    }

    let initial = place(400, 400)
    precondition(initial == CGRect(x: 416, y: 344, width: 40, height: 40))
    precondition(place(435, 365, from: initial) == initial, "must stay reachable")
    precondition(place(700, 400, from: initial) == place(700, 400))
    precondition(place(999, 0).origin == CGPoint(x: 943, y: 60))
    precondition(place(0, 799).maxY <= usable.maxY)
    precondition(left.contains(place(-899, -199)))
    precondition(above.contains(place(400, 800, from: place(400, 799))))
    precondition(usable.contains(place(0, 300, from: place(-1, 300))))
    precondition(PresencePlacement.frame(at: .zero, displays: []) == nil)
    for (screen, visible) in displays {
      for x in stride(from: screen.minX, to: screen.maxX, by: 13) {
        for y in stride(from: screen.minY, to: screen.maxY, by: 17) {
          let frame = place(x, y)
          let compact = PresencePlacement.quickFrame(at: frame, within: visible, expanded: false)!
          let reply = PresencePlacement.quickFrame(at: frame, within: visible, expanded: true)!
          precondition(visible.contains(compact) && visible.contains(reply))
          precondition(compact.minX == reply.minX && compact.height < reply.height)
          precondition(visible.contains(frame) && !frame.contains(CGPoint(x: x, y: y)))
        }
      }
    }
    print("Presence placement passed")
  }
}
