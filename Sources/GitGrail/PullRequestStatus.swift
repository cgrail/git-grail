import GrailCore
import SwiftUI

/// The state of a pull request: draft, review, conflicts and checks. Each check links to its page.
/// A failed check opens the list.
struct PullRequestStatus: View {
    let pr: PullRequest
    @State private var expanded: Bool?

    var body: some View {
        let checks = pr.statusCheckRollup
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if pr.isDraft { chip("Draft", .secondary) }
                switch pr.reviewDecision {
                case "APPROVED": chip("Approved", .green)
                case "CHANGES_REQUESTED": chip("Changes requested", .red)
                case "REVIEW_REQUIRED": chip("Review required", .orange)
                default: EmptyView()
                }
                if pr.isOpen && pr.mergeable == "CONFLICTING" { chip("Conflicts with main", .red) }
            }
            if let result = pr.checkResult {
                DisclosureGroup(isExpanded: Binding { expanded ?? (result == .failed) } set: { expanded = $0 }) {
                    ForEach(checks, id: \.self) { c in
                        HStack(spacing: 6) {
                            CheckIcon(result: c.result)
                            if let url = c.url { Link(c.title, destination: url) } else { Text(c.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        CheckIcon(result: result)
                        Text(summary(checks))
                    }
                }
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func summary(_ checks: [Check]) -> String {
        let failed = checks.filter { $0.result == .failed }.count
        let pending = checks.filter { $0.result == .pending }.count
        let passed = checks.filter { $0.result == .passed }.count
        if failed > 0 { return "\(failed) of \(checks.count) checks failed" }
        if pending > 0 { return "\(pending) of \(checks.count) checks are running" }
        return passed == checks.count ? "All \(checks.count) checks passed" : "\(passed) of \(checks.count) checks passed"
    }

    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text).bold().foregroundStyle(color)
            .padding(.horizontal, 6).background(color.opacity(0.15), in: Capsule())
    }
}

struct CheckIcon: View {
    let result: CheckResult

    var body: some View {
        switch result {
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("Passed")
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).help("Failed")
        case .pending: Image(systemName: "clock.fill").foregroundStyle(.orange).help("Running")
        case .skipped: Image(systemName: "minus.circle").foregroundStyle(.secondary).help("Skipped")
        }
    }
}
