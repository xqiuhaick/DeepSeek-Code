import SwiftUI

struct PhoneConnectionView: View {
    @Environment(AppState.self) private var appState

    var compact: Bool = false
    var autoCheckOnAppear: Bool = false

    private var phoneStatus: PhoneConnectionStatus {
        appState.phoneConnectionStatus
    }

    private var isCheckingPhone: Bool {
        appState.isCheckingPhoneConnection
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: phoneStatus.systemImage)
                .font(.system(size: compact ? 15 : 17, weight: .medium))
                .foregroundStyle(statusTint)
                .frame(width: compact ? 26 : 28, height: compact ? 26 : 28)
                .background(statusTint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 3) {
                Text("连接手机")
                    .font(.system(size: compact ? 12 : 13, weight: .semibold))
                if let binding = appState.phoneImBindingLabel {
                    Text("IM 已绑定：\(binding)")
                        .font(.system(size: 11))
                        .foregroundStyle(.green)
                }
                Text(phoneStatus.message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(compact ? 3 : 4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button {
                appState.checkPhoneConnection()
            } label: {
                if isCheckingPhone {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 56)
                } else {
                    Label(phoneStatus.actionTitle, systemImage: "iphone.gen3.radiowaves.left.and.right")
                }
            }
            .buttonStyle(ApprovalSecondaryButtonStyle())
            .controlSize(.small)
            .disabled(isCheckingPhone)
            .help("通过 OpenClaw 检查手机节点；未安装 OpenClaw 时回退到 ADB 设备检查。")
        }
        .padding(10)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.cardBorder))
        .onAppear {
            if autoCheckOnAppear {
                appState.checkPhoneConnection()
            }
        }
    }

    private var statusTint: Color {
        switch phoneStatus {
        case .connected:
            return .green
        case .failed:
            return .red
        case .checking:
            return Theme.accent
        case .gatewayDown, .pendingApproval, .missingOpenClaw, .disconnected:
            return .orange
        case .idle:
            return .secondary
        }
    }
}

struct PhoneConnectionPanelView: View {
    @Environment(AppState.self) private var appState
    @State private var installTarget: PhoneInstallTarget = .feishu

    private var qr: PhoneInstallQRSession { appState.phoneInstallQR }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PhoneConnectionView(autoCheckOnAppear: true)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("扫码连接 IM / 手机节点")
                            .font(.system(size: 13, weight: .semibold))

                        platformPicker
                            .onChange(of: installTarget) { _, _ in
                                appState.cancelPhoneInstallPolling()
                                appState.phoneInstallQR = PhoneInstallQRSession(target: installTarget)
                            }

                        qrCard

                        VStack(alignment: .leading, spacing: 4) {
                            Text(installTarget.scanHint)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Text("在手机端确认授权后会自动绑定。")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                            if !qr.displayUserCode.isEmpty, qr.phase == .showing {
                                Text("授权码 \(qr.displayUserCode)")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            }
                        }
                    }

                    clawChannelSection

                    if !appState.clawService.mirrorLog.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("IM 消息镜像")
                                .font(.system(size: 13, weight: .semibold))
                            ForEach(appState.clawService.mirrorLog.suffix(8).reversed()) { entry in
                                HStack(alignment: .top, spacing: 6) {
                                    Text(entry.direction == .inbound ? "←" : "→")
                                        .foregroundStyle(.secondary)
                                    Text(entry.text)
                                        .font(.system(size: 11))
                                        .lineLimit(2)
                                }
                            }
                        }
                    }

                    Text("连接后，自动化可以通过 OpenClaw 手机节点执行移动端操作。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.appBackground)
        .onDisappear {
            appState.cancelPhoneInstallPolling()
        }
    }

    private var clawChannelSection: some View {
        let platform: ClawPlatform = switch installTarget {
        case .feishu: .feishu
        case .lark: .lark
        case .weixin: .wechat
        case .openClaw: .openclaw
        }
        let channel = appState.clawService.channel(for: platform)
            ?? ClawChannel(platform: platform, label: installTarget.label)

        return VStack(alignment: .leading, spacing: 10) {
            Text("频道 Agent 人设")
                .font(.system(size: 13, weight: .semibold))
            themedInputField("助手名称", text: Binding(
                get: { channel.agentName },
                set: { v in updateChannel(platform: platform, label: installTarget.label) { $0.agentName = v } }
            ))
            themedInputField("性格", text: Binding(
                get: { channel.personality },
                set: { v in updateChannel(platform: platform, label: installTarget.label) { $0.personality = v } }
            ))
            themedInputField("回复规则", text: Binding(
                get: { channel.replyRules },
                set: { v in updateChannel(platform: platform, label: installTarget.label) { $0.replyRules = v } }
            ))
            Toggle("镜像消息到 GUI", isOn: Binding(
                get: { channel.mirrorToGUI },
                set: { v in updateChannel(platform: platform, label: installTarget.label) { $0.mirrorToGUI = v } }
            ))
            .toggleStyle(.switch)
            Button("打开频道调试对话") {
                let t = appState.clawDebugThread(for: channel)
                appState.selectThread(t.id)
            }
            .buttonStyle(ApprovalSecondaryButtonStyle())
        }
        .padding(12)
        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }

    private var platformPicker: some View {
        HStack(spacing: 6) {
            ForEach(PhoneInstallTarget.allCases) { target in
                Button {
                    installTarget = target
                } label: {
                    Text(target.label)
                        .font(.system(size: 12, weight: installTarget == target ? .semibold : .medium))
                        .foregroundStyle(installTarget == target ? .primary : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            installTarget == target ? Theme.sidebarRowSelected : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .background(Theme.sidebarBackground, in: Capsule())
    }

    private func themedInputField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.sidebarBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
    }

    private func updateChannel(platform: ClawPlatform, label: String, mutate: (inout ClawChannel) -> Void) {
        var ch = appState.clawService.channel(for: platform) ?? ClawChannel(platform: platform, label: label)
        mutate(&ch)
        if let idx = appState.clawService.channels.firstIndex(where: { $0.platform == platform }) {
            appState.clawService.channels[idx] = ch
        } else {
            appState.clawService.channels.append(ch)
        }
        appState.clawService.save()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("连接手机")
                .font(.system(size: 28, weight: .semibold))
            Text("通过 OpenClaw 连接手机节点，在自动化中执行移动端操作。")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private var qrCard: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Theme.panelBackground)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cardBorder))

                switch qr.phase {
                case .idle:
                    VStack(spacing: 14) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 42))
                            .foregroundStyle(.tertiary)
                        Button("生成授权二维码") {
                            appState.startPhoneInstallQR(target: installTarget)
                        }
                        .buttonStyle(ApprovalPrimaryButtonStyle())
                    }
                    .padding(24)

                case .loading:
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("正在生成二维码…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(32)

                case .showing, .success:
                    VStack(spacing: 8) {
                        QRCodeView(content: qr.url, size: 204)
                        if qr.phase == .showing, qr.timeLeft > 0 {
                            Text("剩余 \(qr.timeLeft) 秒")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        if qr.phase == .success {
                            Label("绑定成功", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(16)

                case .error:
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 28))
                            .foregroundStyle(.orange)
                        Text(qr.error.isEmpty ? "生成二维码失败" : qr.error)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 280)
                        Button("重试") {
                            appState.startPhoneInstallQR(target: installTarget)
                        }
                        .buttonStyle(ApprovalSecondaryButtonStyle())
                    }
                    .padding(24)
                }
            }
            .frame(height: 250)
        }
    }
}
