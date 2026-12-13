import Foundation
import LocalAuthentication

/// Holds the auth context until the system calls back. `LAContext` is not `Sendable`.
private final class BiometricPrompt: @unchecked Sendable {
    let context: LAContext
    init(_ context: LAContext) { self.context = context }
}

/// Presents Touch ID, then the Mac password or Apple Watch.
/// The call has to happen on the main actor. A background waiter never sees the sheet,
/// so the Read button stays busy and history never loads.
/// Returns 0 authenticated, 1 failed or cancelled, 2 no auth available.
@MainActor
public func biometricUnlock(reason: String) async -> Int32 {
    let context = LAContext()
    context.localizedCancelTitle = "Cancel"
    let policy: LAPolicy = .deviceOwnerAuthentication
    var evalError: NSError?
    guard context.canEvaluatePolicy(policy, error: &evalError) else { return 2 }
    let prompt = BiometricPrompt(context)
    return await withCheckedContinuation { continuation in
        prompt.context.evaluatePolicy(policy, localizedReason: reason) { success, _ in
            _ = prompt
            continuation.resume(returning: success ? 0 : 1)
        }
    }
}
