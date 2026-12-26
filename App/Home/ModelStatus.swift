/// Names the models in use. Shown in session details and Advanced, not on the main screen.
enum ModelStatus {
    static func label(online: Bool, running: Bool, liveActions: Bool?) -> String {
        if let liveActions {
            return liveActions
                ? "GPT-Live 1.2 · Screen + mic\nSol Ultrafast · Actions enabled"
                : "GPT-Live 1.2 · Screen + mic · Read only"
        }
        if running {
            return online ? "Talk · Terra · Screen and transcript sharing" : "Talk · On-device commands"
        }
        return online ? "GPT-Live 1.2 · Voice and screen\nSol Ultrafast · Optional phone actions" : "Save an OpenAI key and turn on Use OpenAI."
    }
}
