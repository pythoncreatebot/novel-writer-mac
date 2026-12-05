import SwiftUI

/// 重新编号“第X章”：调整顺序、拆分合并后用
struct RenumberSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var changes: [BookStore.RenumberChange] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("重新编号章节").font(.headline)
            if changes.isEmpty {
                Spacer()
                Text("章节编号已经是连续的，不需要改。").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                Text("按左侧顺序把“第X章”重新编号（跨卷连续），章名后半部分不变。楔子、番外等不参与编号。将修改 \(changes.count) 个章名：")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                List(changes) { c in
                    HStack {
                        Text(c.old).foregroundStyle(.secondary).lineLimit(1)
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                        Text(c.new).lineLimit(1)
                    }
                }
                .listStyle(.inset)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("重新编号") { store.applyRenumber(changes); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(changes.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520, height: 460)
        .onAppear { changes = store.renumberPreview() }
    }
}
