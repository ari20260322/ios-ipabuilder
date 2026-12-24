import SwiftUI

private struct ScrollOffsetPrefKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ContentHeightPrefKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct MainView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var scrollOffset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0

    var body: some View {
        ZStack {
            Theme.bgCream.ignoresSafeArea()

            VStack(spacing: 0) {
                // Toolbar (#5D4037, status bar safe area #4E342E)
                toolbarView

                // Share receive banner
                if !viewModel.pendingShareFiles.isEmpty {
                    shareBannerView
                }

                // White header: Search + Scope chips + Breadcrumbs
                whiteHeaderView

                // Error bar
                if !viewModel.errorMessage.isEmpty {
                    errorBarView
                }

                // Upload progress bar
                if let prog = viewModel.uploadProgress {
                    uploadProgressView(prog)
                }

                // Entry list + FastScroller + Empty state
                listAreaView
            }

            // Floating Action Button (+)
            if viewModel.isConfigured {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Button {
                            viewModel.onFabTapped()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 56, height: 56)
                                .background(Theme.brownPrimary)
                                .clipShape(Circle())
                                .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 5)
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 18)
                        .padding(.bottom, 22)
                    }
                }
                .zIndex(15)
            }

            // Slide-in Setup screen (mirrors mock's slide transition)
            if viewModel.showSetup {
                SetupView(viewModel: viewModel)
                    .transition(.move(edge: .trailing))
                    .zIndex(25)
            }

            // Dialogs
            if viewModel.showFabMenu {
                FabMenuDialog(
                    hasPendingShare: !viewModel.pendingShareFiles.isEmpty,
                    onNewFolder: {
                        viewModel.showFabMenu = false
                        viewModel.showNewFolderDialog = true
                    },
                    onUploadFiles: {
                        viewModel.showFabMenu = false
                        if !viewModel.pendingShareFiles.isEmpty {
                            viewModel.uploadPendingSharedFiles()
                        } else {
                            viewModel.showDocumentPicker = true
                        }
                    },
                    onUploadPhotos: {
                        viewModel.showFabMenu = false
                        viewModel.showPhotoPicker = true
                    },
                    onClose: { viewModel.showFabMenu = false }
                )
            }

            if viewModel.showNewFolderDialog {
                NewFolderDialog(
                    onCancel: { viewModel.showNewFolderDialog = false },
                    onCreate: { name in viewModel.createFolder(name: name) }
                )
            }

            if let info = viewModel.selectedFileInfo, let cfg = viewModel.config {
                FileInfoDialog(
                    entry: info,
                    host: cfg.host,
                    currentShare: viewModel.currentShare,
                    currentPath: viewModel.currentPath,
                    onClose: { viewModel.selectedFileInfo = nil }
                )
            }

            // Toast
            ToastOverlay(message: viewModel.toastMessage)
        }
        .animation(.easeInOut(duration: 0.28), value: viewModel.showSetup)
        .sheet(
            isPresented: Binding(
                get: { viewModel.showDocumentPicker || viewModel.showPhotoPicker },
                set: { presented in
                    if !presented {
                        viewModel.showDocumentPicker = false
                        viewModel.showPhotoPicker = false
                    }
                }
            )
        ) {
            if viewModel.showDocumentPicker {
                DocumentPickerView { files in
                    viewModel.showDocumentPicker = false
                    if !files.isEmpty {
                        viewModel.uploadFiles(files, fromShare: false)
                    }
                }
            } else {
                PhotoVideoPickerView { files in
                    viewModel.showPhotoPicker = false
                    if !files.isEmpty {
                        viewModel.uploadFiles(files, fromShare: false)
                    }
                }
            }
        }
        .preferredColorScheme(.light)
    }

    // MARK: - Subviews

    private var toolbarView: some View {
        HStack(spacing: 6) {
            Button {
                viewModel.showSetup = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 19))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                viewModel.reloadCurrent()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
                    .rotationEffect(.degrees(viewModel.isLoading ? 360 : 0))
                    .animation(
                        viewModel.isLoading
                            ? .linear(duration: 0.7).repeatForever(autoreverses: false)
                            : .default,
                        value: viewModel.isLoading
                    )
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)

            sortButton(field: .date, activeUp: "日↑", activeDown: "日↓", inactive: "日")
            sortButton(field: .name, activeUp: "名↑", activeDown: "名↓", inactive: "名")
        }
        .padding(.horizontal, 8)
        .frame(height: 56)
        .background(Theme.brownPrimary)
        .background(Theme.brownDark.ignoresSafeArea(edges: .top))
    }

    private func sortButton(field: SortField, activeUp: String, activeDown: String, inactive: String) -> some View {
        let isActive = viewModel.sortOption.field == field
        let label = isActive ? (viewModel.sortOption.ascending ? activeUp : activeDown) : inactive
        return Button {
            viewModel.onSortFieldTapped(field)
        } label: {
            Text(label)
                .font(.system(size: 12.5, weight: isActive ? .bold : .medium))
                .foregroundColor(isActive ? .white : Color.white.opacity(0.75))
                .frame(minWidth: 44, minHeight: 32)
                .padding(.horizontal, 6)
                .background(isActive ? Color.white.opacity(0.20) : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isActive ? Color.white.opacity(0.90) : Color.clear, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var shareBannerView: some View {
        HStack(spacing: 8) {
            Text("\(viewModel.pendingShareFiles.count)件のファイルを共有受信中：保存先を選んでください")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
                .lineLimit(2)
            Spacer()
            Button {
                viewModel.cancelPendingShare()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Theme.brownPrimary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.bgChipInactive)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Theme.divider),
            alignment: .bottom
        )
    }

    private var whiteHeaderView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Search Box
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(Theme.textSecondary)

                TextField("ファイル・フォルダを検索", text: $viewModel.searchInput)
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textPrimary)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .onChange(of: viewModel.searchInput) { newVal in
                        viewModel.onSearchInputChanged(newVal)
                    }
                    .onSubmit {
                        viewModel.triggerImmediateSearch()
                    }

                if !viewModel.searchInput.isEmpty {
                    Button {
                        viewModel.clearSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(Theme.bgSearch)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.borderSoft, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            // Search Scope Chips
            if !viewModel.activeQuery.isEmpty {
                HStack(spacing: 8) {
                    scopeChip(title: "現在のフォルダ", scope: .current)
                    scopeChip(title: "すべて（サブ含む）", scope: .all)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            // Breadcrumbs
            if viewModel.isConfigured {
                ScrollViewReader { crumbProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 2) {
                            let crumbs = viewModel.breadcrumbs
                            ForEach(Array(crumbs.enumerated()), id: \.element.id) { idx, crumb in
                                let isLast = (idx == crumbs.count - 1)
                                Button {
                                    if !isLast {
                                        viewModel.navigateToBreadcrumb(crumb)
                                    }
                                } label: {
                                    Text(crumb.label)
                                        .font(.system(size: 13, weight: isLast ? .bold : .semibold))
                                        .foregroundColor(isLast ? Theme.textPrimary : Theme.brownAccent)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                }
                                .buttonStyle(.plain)
                                .disabled(isLast)
                                .id(crumb.id)

                                if !isLast {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(Theme.textSecondary)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.top, 2)
                        .padding(.bottom, 10)
                    }
                    .onChange(of: viewModel.breadcrumbs.count) { _ in
                        if let lastId = viewModel.breadcrumbs.last?.id {
                            withAnimation(.easeOut(duration: 0.2)) {
                                crumbProxy.scrollTo(lastId, anchor: .trailing)
                            }
                        }
                    }
                }
            }
        }
        .background(Theme.surfaceWhite)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Theme.divider),
            alignment: .bottom
        )
    }

    private func scopeChip(title: String, scope: SearchScope) -> some View {
        let active = viewModel.searchScope == scope
        return Button {
            viewModel.onScopeChanged(scope)
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(active ? .white : Theme.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(active ? Theme.brownPrimary : Theme.bgChipInactive)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var errorBarView: some View {
        HStack {
            Text(viewModel.errorMessage)
                .font(.system(size: 13))
                .foregroundColor(Theme.errorRed)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.errorBg)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Theme.errorBorder),
            alignment: .bottom
        )
    }

    private func uploadProgressView(_ prog: UploadProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("アップロード中 (\(prog.currentIndex)/\(prog.totalCount)): \(prog.currentFileName)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
                .lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.bgChipInactive)
                        .frame(height: 4)
                    Capsule()
                        .fill(Theme.brownPrimary)
                        .frame(width: max(8, geo.size.width * prog.fraction), height: 4)
                        .animation(.easeInOut(duration: 0.2), value: prog.fraction)
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.surfaceWhite)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Theme.divider),
            alignment: .bottom
        )
    }

    private var listAreaView: some View {
        GeometryReader { outerGeo in
            ZStack(alignment: .trailing) {
                if !viewModel.isConfigured || (viewModel.displayedEntries.isEmpty && !viewModel.isLoading) {
                    VStack(spacing: 14) {
                        Spacer()
                        Text(viewModel.emptyStateMessage)
                            .font(.system(size: 14))
                            .foregroundColor(Theme.textSecondary)
                            .multilineTextAlignment(.center)

                        if !viewModel.isConfigured {
                            Button("SMB接続設定を開く") {
                                viewModel.showSetup = true
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Theme.brownPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 24)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 0) {
                                ForEach(viewModel.displayedEntries) { entry in
                                    entryRowView(entry)
                                        .id(entry.id)
                                    Divider()
                                        .background(Theme.divider)
                                }
                                // Bottom padding so FAB doesn't obscure last row
                                Color.clear.frame(height: 88)
                            }
                            .background(
                                GeometryReader { innerGeo in
                                    Color.clear
                                        .preference(
                                            key: ScrollOffsetPrefKey.self,
                                            value: -innerGeo.frame(in: .named("entryListSpace")).minY
                                        )
                                        .preference(
                                            key: ContentHeightPrefKey.self,
                                            value: innerGeo.size.height
                                        )
                                }
                            )
                        }
                        .coordinateSpace(name: "entryListSpace")
                        .refreshable {
                            await viewModel.refreshAsync()
                        }
                        .onPreferenceChange(ScrollOffsetPrefKey.self) { val in
                            scrollOffset = val
                        }
                        .onPreferenceChange(ContentHeightPrefKey.self) { val in
                            contentHeight = val
                        }
                        .overlay(alignment: .trailing) {
                            FastScrollerOverlay(
                                itemCount: viewModel.displayedEntries.count,
                                contentHeight: contentHeight,
                                viewportHeight: outerGeo.size.height,
                                scrollOffset: scrollOffset
                            ) { ratio in
                                let count = viewModel.displayedEntries.count
                                guard count > 0 else { return }
                                let idx = min(count - 1, max(0, Int(ratio * CGFloat(count - 1))))
                                proxy.scrollTo(viewModel.displayedEntries[idx].id, anchor: .top)
                            }
                        }
                    }
                }

                if viewModel.isLoading && viewModel.displayedEntries.isEmpty {
                    VStack {
                        Spacer()
                        ProgressView()
                            .tint(Theme.brownPrimary)
                            .scaleEffect(1.1)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .onAppear { viewportHeight = outerGeo.size.height }
            .onChange(of: outerGeo.size.height) { h in viewportHeight = h }
        }
    }

    private func entryRowView(_ entry: SmbEntry) -> some View {
        Button {
            viewModel.onEntryTapped(entry)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(entry.isDirectory ? Theme.brownPrimary : Theme.bgChipInactive)
                        .frame(width: 42, height: 42)
                    Image(systemName: entry.isDirectory ? "folder.fill" : "doc.text.fill")
                        .font(.system(size: 18))
                        .foregroundColor(entry.isDirectory ? .white : Theme.brownPrimary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)

                    if !entry.parentDisplayPath.isEmpty {
                        Text(entry.parentDisplayPath)
                            .font(.system(size: 12))
                            .foregroundColor(Theme.brownAccent)
                            .lineLimit(1)
                    }

                    Text(FileHelpers.formatDateTime(entry.lastModifiedMillis))
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textSecondary)
                }

                Spacer()

                if entry.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.textSecondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.surfaceWhite)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
