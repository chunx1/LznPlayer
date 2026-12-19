import AppKit

let application = NSApplication.shared
let controller = PlayerController()
application.setActivationPolicy(.regular)
application.delegate = controller
application.run()
