import AppKit

// Run with just the target build open. Never read titles or pixels.
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "local.evie.companion")
guard apps.count == 1, let app = apps.first else { fatalError("Expected one instance") }
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] ?? []
let visible = windows.contains { w in
  guard w["kCGWindowOwnerPID"] as? Int32 == app.processIdentifier,
    w["kCGWindowLayer"] as? Int == 0,
    let bounds = w["kCGWindowBounds"] as? [String: CGFloat],
    let x = bounds["X"], let y = bounds["Y"],
    let width = bounds["Width"], let height = bounds["Height"]
  else { return false }
  let frame = CGRect(x: x, y: y, width: width, height: height)
  print("Evie window:", frame)
  return width >= 380 && height >= 300 && frame.intersects(CGDisplayBounds(CGMainDisplayID()))
}
guard visible, app.activationPolicy == .regular else {
  print("FAIL: missing visible window or Dock presence")
  exit(1)
}
print("PASS: one regular Evie instance with a visible window")
