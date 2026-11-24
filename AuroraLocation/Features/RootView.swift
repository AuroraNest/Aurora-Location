import CoreLocation
import MapKit
import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var state: AppState
    @State private var showingConnection = false

    var body: some View {
        TabView {
            FixedLocationView(showingConnection: $showingConnection)
                .tabItem { Label("定点", systemImage: "mappin.circle.fill") }

            WalkingView()
                .tabItem { Label("步行", systemImage: "figure.walk") }
        }
        .tint(Color(red: 0.32, green: 0.28, blue: 0.82))
        .sheet(isPresented: $showingConnection) {
            ConnectionSheet(state: state)
        }
        .sheet(isPresented: $state.showSetup) {
            SetupView(state: state)
        }
        .alert("发生错误", isPresented: Binding(
            get: { !showingConnection && !state.showSetup && state.errorMessage != nil },
            set: { if !$0 { state.errorMessage = nil } }
        )) {
            if !state.isSimulating && (state.connectionMode == .existing || state.connectionMode == .integratedProxy) {
                Button("换一种定位方式") {
                    state.errorMessage = nil
                    showingConnection = true
                }
            }
            Button("好", role: .cancel) { state.errorMessage = nil }
        } message: {
            Text(state.errorMessage ?? "")
        }
    }
}

struct FixedLocationView: View {
    @EnvironmentObject private var state: AppState
    @Binding var showingConnection: Bool
    @FocusState private var searchFocused: Bool
    @State private var showingSavedPlaces = false
    @State private var centerRequest = 0
    @State private var locationUnavailable = false

    @State private var searchText = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var searchError: String?
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var localSearch: MKLocalSearch?
    @State private var activeSearchID: UUID?
    @State private var geocoder = CLGeocoder()
    @State private var geocodeTask: Task<Void, Never>?
    @State private var showingCoordinateEntry = false
    @State private var showingFavoriteEntry = false
    @State private var favoriteName = ""
    @State private var showingOutdoorHelp = false
    @State private var showingCellularSetup = false
    @AppStorage(CellularShortcut.installedKey) private var cellularInstalled = false

    var body: some View {
        VStack(spacing: 0) {
            header
            mapArea
            if !searchFocused { selectionCard }
        }
        .background(Color(uiColor: .systemBackground))
        .task {
            state.refresh()
            reverseGeocode(state.selected)
            await state.resumeCellularRecovery()
        }
        .sheet(isPresented: $showingCellularSetup) {
            CellularShortcutSetupView(state: state)
        }
        .sheet(isPresented: $showingCoordinateEntry) {
            CoordinateEntryView { coordinate, name in
                select(coordinate, name: name)
            }
        }
        .sheet(isPresented: $showingSavedPlaces) {
            NavigationStack {
                List {
                    savedPlacesSection(title: "收藏", places: state.favorites, delete: state.removeFavorite)
                    savedPlacesSection(title: "最近使用", places: state.recents, delete: state.removeRecent)
                }
                .navigationTitle("收藏与最近")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showingSavedPlaces = false }
                    }
                }
            }
        }
        .alert("无法读取当前位置", isPresented: $locationUnavailable) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请在系统设置允许 Aurora Location 使用位置, 或稍后再试.")
        }
        .alert("蜂窝定位", isPresented: $showingOutdoorHelp) {
            Button("取消", role: .cancel) {}
            Button("已关闭蜂窝, 继续定位") { Task { await state.executeOutdoor() } }
        } message: {
            Text("本机 VPN 已连接. 关闭蜂窝数据后继续. 定位指令完成后可重新开启蜂窝.")
        }
        .alert("收藏位置", isPresented: $showingFavoriteEntry) {
            TextField("名称", text: $favoriteName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                state.addFavorite(name: favoriteName.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Aurora Location")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                iconButton("设置", icon: "gearshape") {
                    searchFocused = false
                    state.showSetup = true
                }
                .font(.title3)
                .foregroundStyle(.primary)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("搜索地点或坐标", text: $searchText,
                          prompt: Text("搜索地点或坐标").foregroundStyle(.secondary))
                    .focused($searchFocused)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit {
                        searchFocused = false
                        search()
                    }
                    .onChange(of: searchText) { _, _ in cancelSearch() }
                    .disabled(isActionBusy)
                if isSearching { ProgressView().controlSize(.small) }
                if !searchText.isEmpty {
                    iconButton("清空搜索", icon: "xmark.circle.fill") { searchText = "" }
                        .foregroundStyle(.secondary)
                }
                iconButton("输入坐标", icon: "number") {
                    searchFocused = false
                    showingCoordinateEntry = true
                }
                .font(.body.weight(.semibold))
                .disabled(isActionBusy)
            }
            .buttonStyle(.plain)
            .padding(.leading, 12)
            .frame(minHeight: 48)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 13))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var mapArea: some View {
        NativeMapView(selected: state.selected, applied: state.isSimulating ? state.appliedCoordinate : nil,
                      centerRequest: centerRequest, onLocationUnavailable: { locationUnavailable = true }) {
            guard !isActionBusy else { return }
            searchFocused = false
            cancelSearch()
            select($0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            if !searchFocused && searchResults.isEmpty && searchError == nil {
                Button {
                    showingConnection = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: state.wifiAvailable ? "wifi" : "antenna.radiowaves.left.and.right")
                        Text("\(state.wifiAvailable ? "Wi-Fi" : "无 Wi-Fi") · \(state.connectionMode.title)")
                            .lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(.regularMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换定位方式, 当前: \(state.connectionMode.title)")
                .accessibilityValue(state.wifiAvailable ? "Wi-Fi" : "无 Wi-Fi")
                .padding(12)
            }
        }
        .overlay(alignment: .bottom) {
            if !searchFocused && searchResults.isEmpty && searchError == nil {
                HStack {
                    Button {
                        showingSavedPlaces = true
                    } label: {
                        Text("收藏与最近")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .disabled(isActionBusy)
                    Spacer()
                    iconButton("回到当前位置", icon: "location") { centerRequest += 1 }
                        .font(.title3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .padding(12)
                .padding(.bottom, 17)
            }
        }
        .overlay(alignment: .top) { searchResultsPanel }
    }

    @ViewBuilder
    private var searchResultsPanel: some View {
        if let searchError {
            HStack(alignment: .top) {
                Text(searchError)
                    .font(.subheadline)
                Spacer()
                iconButton("关闭搜索提示", icon: "xmark") { cancelSearch() }
            }
            .padding(.leading, 12)
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(12)
        } else if !searchResults.isEmpty {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(searchResults, id: \.self) { item in
                        Button {
                            let coordinate = Coordinate(latitude: item.placemark.coordinate.latitude,
                                                        longitude: item.placemark.coordinate.longitude)
                            select(coordinate, name: item.name)
                            searchFocused = false
                            cancelSearch()
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name ?? "未命名地点")
                                if let address = item.placemark.title {
                                    Text(address).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isActionBusy)
                        Divider()
                    }
                }
            }
            .frame(maxHeight: 245)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(12)
        }
    }

    private var selectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if state.isSimulating || state.needsLocationRecovery { sessionRow }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    if state.isSimulating && state.appliedSelection != state.selected {
                        Text("待应用")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(state.selectedName.isEmpty ? state.selected.label : state.selectedName)
                        .font(.title3.weight(.bold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(state.selected.label)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                let saved = state.favorites.contains { $0.coordinate == state.selected }
                iconButton(saved ? "编辑收藏" : "收藏此位置", icon: saved ? "star.fill" : "star") {
                    favoriteName = state.selectedName.isEmpty ? state.selected.label : state.selectedName
                    showingFavoriteEntry = true
                }
                .font(.title3)
                .disabled(isActionBusy)
            }
            if state.isBusy && !state.isWalkingSessionActive && !state.pairing.isBusy {
                ProgressView(state.automaticOutdoorStatus ?? "正在处理")
                    .font(.footnote)
                if state.canCancelAutomaticOutdoor {
                    Button("取消并恢复蜂窝") { Task { await state.cancelAutomaticOutdoor() } }
                        .frame(minHeight: 44)
                } else if state.canCancelAuroraVPN {
                    Button("取消连接") { state.cancelAuroraVPNConnection() }
                        .frame(minHeight: 44)
                }
            } else if state.isOutdoorPrepared {
                Button("取消蜂窝准备") { Task { await state.cancelOutdoorPreparation() } }
                    .frame(minHeight: 44)
            } else if !state.isSimulating && !state.needsCellularRecovery && state.connectionMode == .existing {
                Text("保持小火箭连接, 然后开始定位.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !state.isWalkingSessionActive {
                Toggle(isOn: $state.fixedOffsetEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("轻微坐标偏移").font(.subheadline.weight(.medium))
                        Text("每次应用随机偏移 5 米以内, 本次保持固定")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 44)
                .disabled(isActionBusy)

                if let applied = state.appliedCoordinate, applied != state.appliedSelection {
                    Text("实际定位: \(applied.label)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Button(action: primaryAction) {
                Text(primaryTitle)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(.white)
                    .background(.tint, in: RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain)
            .disabled(isActionBusy || (state.isWalkingSessionActive && !state.needsCellularRecovery))
            .opacity(isActionBusy || (state.isWalkingSessionActive && !state.needsCellularRecovery) ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                .fill(Color(uiColor: .systemBackground))
                .shadow(color: .black.opacity(0.08), radius: 9, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var sessionRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                sessionStatus.fixedSize()
                Spacer(minLength: 0)
                restoreButton.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                sessionStatus
                restoreButton
            }
        }
    }

    private var sessionStatus: some View {
        Label(state.isWalkingSessionActive ? "步行会话进行中" :
                (state.isSimulating ? "指令已完成" : "定位状态待确认"),
              systemImage: state.isSimulating ? "checkmark.circle.fill" : "exclamationmark.circle")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
    }

    private var restoreButton: some View {
        Button {
            execute(.clear)
        } label: {
            Text("恢复真实定位")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.tint.opacity(0.35))
                }
                .contentShape(Rectangle())
        }
        .disabled(isActionBusy || state.needsCellularRecovery)
    }

    private func iconButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var primaryTitle: String {
        if state.needsCellularRecovery && !state.isBusy { return "恢复蜂窝" }
        if state.isOutdoorPrepared { return "继续蜂窝定位" }
        if state.isWalkingSessionActive { return "步行会话进行中" }
        if state.isSimulating { return state.appliedSelection == state.selected ? "重新应用位置" : "应用选中位置" }
        return "开始模拟定位"
    }

    private func primaryAction() {
        searchFocused = false
        if state.needsCellularRecovery {
            Task { await state.recoverCellular() }
        } else if state.isOutdoorPrepared || (!state.isSimulating && !NetworkStatus.hasWiFiAddress &&
                   state.connectionMode != .existing) {
            startCellular()
        } else {
            Task { await state.execute(.set(state.selected), offsetFixedLocation: true) }
        }
    }

    private var isActionBusy: Bool { state.isBusy || state.pairing.isBusy }

    @ViewBuilder
    private func savedPlacesSection(title: String, places: [SavedPlace], delete: @escaping (UUID) -> Void) -> some View {
        Section(title) {
            if places.isEmpty {
                Text("暂无位置")
                    .foregroundStyle(.secondary)
            }
            ForEach(places) { place in
                Button {
                    select(place.coordinate, name: place.name)
                    showingSavedPlaces = false
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(place.name)
                        Text(place.coordinate.label)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(isActionBusy)
                .swipeActions {
                    Button("删除", role: .destructive) { delete(place.id) }
                }
            }
        }
    }

    private func select(_ coordinate: Coordinate, name: String? = nil) {
        guard coordinate.isValid else { return }
        geocodeTask?.cancel()
        geocoder.cancelGeocode()
        state.select(coordinate, name: name)
        if name == nil { reverseGeocode(coordinate) }
    }

    private func reverseGeocode(_ coordinate: Coordinate) {
        geocodeTask?.cancel()
        geocoder.cancelGeocode()
        let requestCoordinate = coordinate
        geocodeTask = Task { @MainActor in
            do {
                let placemark = try await geocoder.reverseGeocodeLocation(
                    CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                ).first
                guard !Task.isCancelled, state.selected == requestCoordinate else { return }
                let name = [placemark?.name, placemark?.locality, placemark?.administrativeArea]
                    .compactMap { $0 }
                    .joined(separator: " ")
                if !name.isEmpty { state.select(requestCoordinate, name: name) }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, state.selected == requestCoordinate else { return }
                state.select(requestCoordinate, name: requestCoordinate.label)
            }
        }
    }

    private func search() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        cancelSearch()
        isSearching = true
        searchError = nil
        searchResults = []
        let requestedQuery = query
        let searchID = UUID()
        activeSearchID = searchID
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let service = MKLocalSearch(request: request)
        localSearch = service
        searchTask = Task { @MainActor in
            defer {
                if activeSearchID == searchID {
                    isSearching = false
                    localSearch = nil
                }
            }
            do {
                let response = try await service.start()
                guard !Task.isCancelled,
                      activeSearchID == searchID,
                      searchText.trimmingCharacters(in: .whitespacesAndNewlines) == requestedQuery else { return }
                guard !response.mapItems.isEmpty else {
                    searchError = "没有与 '\(query)' 匹配的城市, 地址或地点."
                    return
                }
                searchResults = response.mapItems
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      activeSearchID == searchID,
                      searchText.trimmingCharacters(in: .whitespacesAndNewlines) == requestedQuery else { return }
                searchError = "搜索服务暂时不可用, 请稍后重试."
            }
        }
    }

    private func cancelSearch() {
        searchTask?.cancel()
        localSearch?.cancel()
        searchTask = nil
        localSearch = nil
        activeSearchID = nil
        isSearching = false
        searchResults = []
        searchError = nil
    }

    private func execute(_ command: LocationCommand) {
        Task { await state.execute(command) }
    }

    private func startCellular() {
        if state.isOutdoorPrepared && state.connectionMode == .existing {
            showingOutdoorHelp = true
        } else if cellularInstalled || state.isSimulating {
            Task { await state.startAutomaticOutdoor() }
        } else {
            showingCellularSetup = true
        }
    }
}

struct CoordinateEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var name = ""
    @State private var error: String?

    let onSelect: (Coordinate, String?) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("坐标") {
                    TextField("纬度, 例如 40.7580", text: $latitude)
                        .keyboardType(.numbersAndPunctuation)
                    TextField("经度, 例如 -73.9855", text: $longitude)
                        .keyboardType(.numbersAndPunctuation)
                    TextField("名称, 可选", text: $name)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("手工输入坐标")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("选择") {
                        guard let lat = Double(latitude), let lon = Double(longitude) else {
                            error = "请输入有效的数字."
                            return
                        }
                        let coordinate = Coordinate(latitude: lat, longitude: lon)
                        guard coordinate.isValid else {
                            error = "纬度须在 -90...90, 经度须在 -180...180."
                            return
                        }
                        onSelect(coordinate, name.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct NativeMapView: UIViewRepresentable {
    let selected: Coordinate
    var applied: Coordinate? = nil
    var centerRequest = 0
    var onLocationUnavailable: (() -> Void)? = nil
    let onSelect: (Coordinate) -> Void

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsCompass = false
        map.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.didTap(_:))))
        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.didLongPress(_:)))
        map.addGestureRecognizer(longPress)
        context.coordinator.render(selected, applied: applied, on: map, animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect
        coordinator.onLocationUnavailable = onLocationUnavailable
        coordinator.render(selected, applied: applied, on: map, animated: true)
        coordinator.handleCenterRequest(centerRequest, on: map)
    }

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    final class Coordinator: NSObject, MKMapViewDelegate, CLLocationManagerDelegate {
        var onSelect: (Coordinate) -> Void
        var onLocationUnavailable: (() -> Void)?
        private var renderedSelection: Coordinate?
        private var renderedApplied: Coordinate?
        private var previousCenterRequest = 0
        private weak var mapToCenter: MKMapView?
        private lazy var locationManager: CLLocationManager = {
            let manager = CLLocationManager()
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            return manager
        }()

        init(onSelect: @escaping (Coordinate) -> Void) { self.onSelect = onSelect }

        func render(_ coordinate: Coordinate, applied: Coordinate?, on map: MKMapView, animated: Bool) {
            guard renderedSelection != coordinate || renderedApplied != applied else { return }
            let selectionChanged = renderedSelection != coordinate
            renderedSelection = coordinate
            renderedApplied = applied
            let draft = applied != nil && applied != coordinate
            map.removeAnnotations(map.annotations.compactMap { $0 as? LocationPin })
            let target = LocationPin(coordinate, kind: draft ? .draft : (applied == nil ? .selected : .applied))
            map.addAnnotation(target)
            if let applied, draft {
                let previous = LocationPin(applied, kind: .applied)
                map.addAnnotation(previous)
                if selectionChanged {
                    let sourcePoint = MKMapPoint(previous.coordinate)
                    let targetPoint = MKMapPoint(target.coordinate)
                    let bounds = MKMapRect(x: sourcePoint.x, y: sourcePoint.y, width: 1, height: 1)
                        .union(MKMapRect(x: targetPoint.x, y: targetPoint.y, width: 1, height: 1))
                    if sourcePoint.distance(to: targetPoint) < 15_000 && bounds.width < MKMapRect.world.width / 2 {
                        map.setVisibleMapRect(bounds, edgePadding: UIEdgeInsets(top: 92, left: 50, bottom: 86, right: 50),
                                              animated: animated)
                        return
                    }
                }
            }
            if selectionChanged && (!animated || !map.visibleMapRect.contains(MKMapPoint(target.coordinate))) {
                map.setRegion(MKCoordinateRegion(center: target.coordinate,
                                                latitudinalMeters: 1_500, longitudinalMeters: 1_500),
                              animated: animated)
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? LocationPin else { return nil }
            let view = MKAnnotationView(annotation: pin, reuseIdentifier: nil)
            let color = pin.kind == .draft ? UIColor.label : UIColor(red: 0.32, green: 0.28, blue: 0.82, alpha: 1)
            let glyph = UIImage(systemName: pin.kind == .draft ? "mappin.circle" : "mappin.circle.fill")
            let icon = UIImageView(image: glyph?.withTintColor(color, renderingMode: .alwaysOriginal))
            icon.frame = CGRect(x: 0, y: 0, width: 34, height: 34)
            icon.contentMode = .scaleAspectFit
            icon.backgroundColor = .systemBackground
            icon.layer.cornerRadius = 17
            view.bounds = icon.bounds
            view.centerOffset = CGPoint(x: 0, y: -13)
            view.addSubview(icon)
            if let title = pin.title {
                let badge = UILabel()
                badge.text = title
                badge.font = .preferredFont(forTextStyle: .caption2)
                badge.textColor = pin.kind == .draft ? .label : .white
                badge.backgroundColor = pin.kind == .draft ? .systemBackground : color
                badge.textAlignment = .center
                badge.layer.cornerRadius = 7
                badge.clipsToBounds = true
                badge.sizeToFit()
                badge.frame = CGRect(x: (34 - badge.bounds.width - 12) / 2, y: -badge.bounds.height - 9,
                                     width: badge.bounds.width + 12, height: badge.bounds.height + 6)
                view.addSubview(badge)
            }
            view.isAccessibilityElement = true
            view.accessibilityLabel = pin.title ?? "选中位置"
            view.displayPriority = .required
            return view
        }

        func handleCenterRequest(_ request: Int, on map: MKMapView) {
            guard previousCenterRequest != request else { return }
            previousCenterRequest = request
            mapToCenter = map
            requestLocation()
        }

        private func requestLocation() {
            switch locationManager.authorizationStatus {
            case .notDetermined: locationManager.requestWhenInUseAuthorization()
            case .authorizedWhenInUse, .authorizedAlways: locationManager.requestLocation()
            case .denied, .restricted: finishCentering(at: nil)
            @unknown default: finishCentering(at: nil)
            }
        }

        func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            if mapToCenter != nil && manager.authorizationStatus != .notDetermined {
                requestLocation()
            }
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            finishCentering(at: locations.last?.coordinate)
        }

        func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
            finishCentering(at: nil)
        }

        private func finishCentering(at location: CLLocationCoordinate2D?) {
            guard let map = mapToCenter else { return }
            mapToCenter = nil
            if let location {
                map.setCenter(location, animated: true)
            } else {
                Task { @MainActor in onLocationUnavailable?() }
            }
        }

        @objc func didTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let map = recognizer.view as? MKMapView else { return }
            select(map.convert(recognizer.location(in: map), toCoordinateFrom: map))
        }

        @objc func didLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, let map = recognizer.view as? MKMapView else { return }
            select(map.convert(recognizer.location(in: map), toCoordinateFrom: map))
        }

        private func select(_ location: CLLocationCoordinate2D) {
            let coordinate = Coordinate(latitude: location.latitude, longitude: location.longitude)
            guard coordinate.isValid else { return }
            onSelect(coordinate)
        }
    }

    private final class LocationPin: NSObject, MKAnnotation {
        enum Kind { case selected, applied, draft }

        let coordinate: CLLocationCoordinate2D
        let kind: Kind

        init(_ coordinate: Coordinate, kind: Kind) {
            self.coordinate = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
            self.kind = kind
        }

        var title: String? {
            switch kind {
            case .selected: return nil
            case .applied: return "已应用"
            case .draft: return "待应用"
            }
        }
    }
}

struct CellularShortcutSetupView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("一次设置, 之后一键修改") {
                    Text(state.connectionMode == .auroraVPN
                         ? "安装 \(CellularShortcut.name)后, App 会自动关闭 Wi-Fi, 打开 Aurora VPN 并等待连接就绪, 临时关闭蜂窝完成定位, 最后重新开启蜂窝."
                         : "安装 \(CellularShortcut.name)后, App 会自动关闭 Wi-Fi, 连接本机 VPN, 临时关闭蜂窝并修改定位, 最后重新开启蜂窝. 首次运行请允许系统提示.")
                    if let url = Bundle.main.url(forResource: "AuroraCellular", withExtension: "shortcut") {
                        ShareLink("安装配套快捷指令", item: url)
                    }
                    Button("已安装, 开始自动修改") {
                        dismiss()
                        Task { await state.startAutomaticOutdoor() }
                    }
                    .disabled(state.isBusy || state.pairing.isBusy)
                }
                if state.connectionMode == .existing {
                Section("手动方式") {
                    Text("关闭 Wi-Fi 和小火箭, 保持蜂窝开启. 连接后关闭蜂窝, 回主页面继续修改.")
                    Button("连接本机 VPN") {
                        dismiss()
                        Task { await state.prepareOutdoor() }
                    }
                    .disabled(state.isBusy || state.pairing.isBusy)
                }
                }
            }
            .navigationTitle("蜂窝修改设置")
            .toolbar { Button("关闭") { dismiss() } }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
