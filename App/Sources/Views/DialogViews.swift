import SwiftUI

struct ModalBackdrop<Content: View>: View {
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Color(red: 0x3E/255.0, green: 0x27/255.0, blue: 0x23/255.0, opacity: 0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            content()
                .frame(maxWidth: 340)
                .padding(.horizontal, 20)
                .padding(.vertical, 20)
                .background(Theme.surfaceWhite)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Color.black.opacity(0.24), radius: 20, x: 0, y: 12)
                .padding(.horizontal, 20)
        }
        .zIndex(50)
        .transition(.opacity)
    }
}

struct FabMenuDialog: View {
    let hasPendingShare: Bool
    let onNewFolder: () -> Void
    let onUploadFiles: () -> Void
    let onUploadPhotos: () -> Void
    let onClose: () -> Void

    var body: some View {
        ModalBackdrop(onDismiss: onClose) {
            VStack(alignment: .leading, spacing: 0) {
                Text("操作を選択")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Theme.textPrimary)
                    .padding(.bottom, 14)

                VStack(spacing: 4) {
                    dialogOptionRow(icon: "folder.badge.plus", title: "新しいフォルダ", action: onNewFolder)
                    dialogOptionRow(
                        icon: "arrow.up.doc",
                        title: hasPendingShare ? "受信したファイルをここにアップロード" : "ファイルを選択してアップロード",
                        action: onUploadFiles
                    )
                    if !hasPendingShare {
                        dialogOptionRow(icon: "photo.on.rectangle.angled", title: "写真・ビデオから選択", action: onUploadPhotos)
                    }
                }

                HStack {
                    Spacer()
                    Button("キャンセル", action: onClose)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.brownPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .padding(.top, 14)
            }
        }
    }

    private func dialogOptionRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(Theme.brownPrimary)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct NewFolderDialog: View {
    @State private var folderName = ""
    @FocusState private var isFocused: Bool
    let onCancel: () -> Void
    let onCreate: (String) -> Void

    var body: some View {
        ModalBackdrop(onDismiss: onCancel) {
            VStack(alignment: .leading, spacing: 0) {
                Text("新しいフォルダ")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Theme.textPrimary)
                    .padding(.bottom, 14)

                ZStack(alignment: .topLeading) {
                    TextField("フォルダ名を入力", text: $folderName)
                        .font(.system(size: 14))
                        .foregroundColor(Theme.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .submitLabel(.done)
                        .focused($isFocused)
                        .onSubmit { onCreate(folderName) }
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .background(Theme.surfaceWhite)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Theme.borderSoft, lineWidth: 1)
                        )
                        .padding(.top, 7)

                    Text("フォルダ名")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.textSecondary)
                        .padding(.horizontal, 4)
                        .background(Theme.surfaceWhite)
                        .padding(.leading, 10)
                }

                HStack(spacing: 8) {
                    Spacer()
                    Button("キャンセル", action: onCancel)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.brownPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)

                    Button("作成") {
                        onCreate(folderName)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(Theme.brownPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .padding(.top, 16)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                isFocused = true
            }
        }
    }
}

struct FileInfoDialog: View {
    let entry: SmbEntry
    let host: String
    let currentShare: String
    let currentPath: String
    let onClose: () -> Void

    private var locationText: String {
        if !entry.parentDisplayPath.isEmpty {
            return "\(host) / \(entry.parentDisplayPath)"
        }
        let clean = FileHelpers.normalizePath(currentPath)
        if clean.isEmpty {
            return "\(host) / \(currentShare)"
        }
        return "\(host) / \(currentShare) / \(clean.replacingOccurrences(of: "/", with: " / "))"
    }

    var body: some View {
        ModalBackdrop(onDismiss: onClose) {
            VStack(alignment: .leading, spacing: 0) {
                Text("ファイル情報")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Theme.textPrimary)
                    .padding(.bottom, 14)

                VStack(alignment: .leading, spacing: 10) {
                    infoRow(label: "名前", value: entry.name)
                    infoRow(label: "場所", value: locationText)
                    infoRow(label: "サイズ", value: FileHelpers.formatFileSize(entry.sizeBytes))
                    infoRow(label: "更新日時", value: FileHelpers.formatDateTime(entry.lastModifiedMillis))
                }

                HStack {
                    Spacer()
                    Button("閉じる", action: onClose)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.brownPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .padding(.top, 14)
            }
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 68, alignment: .leading)
            Text(value)
                .font(.system(size: 13))
                .foregroundColor(Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SharePickerDialog: View {
    let shares: [SmbEntry]
    let onSelect: (String) -> Void
    let onClose: () -> Void

    var body: some View {
        ModalBackdrop(onDismiss: onClose) {
            VStack(alignment: .leading, spacing: 0) {
                Text("共有フォルダを選択")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Theme.textPrimary)
                    .padding(.bottom, 14)

                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(shares) { sh in
                            Button {
                                onSelect(sh.name)
                            } label: {
                                HStack(spacing: 10) {
                                    ZStack {
                                        Circle()
                                            .fill(Theme.brownPrimary)
                                            .frame(width: 32, height: 32)
                                        Image(systemName: "folder.fill")
                                            .font(.system(size: 14))
                                            .foregroundColor(.white)
                                    }
                                    Text(sh.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(Theme.textPrimary)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 260)

                HStack {
                    Spacer()
                    Button("閉じる", action: onClose)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.brownPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .padding(.top, 12)
            }
        }
    }
}
