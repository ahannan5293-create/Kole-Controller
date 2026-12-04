using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using ControllerHost.App.Services;
using ControllerHost.Protocol;
using QRCoder;
using VirtualGamepad.Core;

namespace ControllerHost.App;

public partial class MainWindow : Window
{
    private readonly HostSettingsService _settingsService;
    private readonly PairingService _pairingService;
    private readonly VirtualGamepadManager _gamepadManager;
    private readonly NetworkReceiverService _networkReceiver;
    private readonly DispatcherTimer _uiTimer;
    private readonly Dictionary<XboxButtons, Border> _testerButtonBadges = new();
    private bool _isInitializing = true;

    public MainWindow()
    {
        InitializeComponent();

        _settingsService = new HostSettingsService();
        _pairingService = new PairingService();
        _gamepadManager = new VirtualGamepadManager(
        [
            new HidMaestroVirtualGamepadBackend(),
            new ViGEmVirtualGamepadBackend(),
        ]);

        if (_settingsService.Current.PreferredBackend != VirtualGamepadBackendKind.None)
        {
            _gamepadManager.SelectBackend(_settingsService.Current.PreferredBackend);
        }

        _networkReceiver = new NetworkReceiverService(_pairingService, _settingsService, _gamepadManager);
        _networkReceiver.RemoteProfileChanged += OnRemoteProfileChanged;
        _networkReceiver.LogAppended += _ => Dispatcher.InvokeAsync(RefreshLogBox);

        BuildTesterButtonGrid();
        LoadInitialPreferences();
        RefreshQrAndPairingPanel();
        RefreshDiagnosticsText();

        _networkReceiver.Start();

        _uiTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(33) };
        _uiTimer.Tick += (_, _) => RefreshLiveTelemetry();
        _uiTimer.Start();

        _isInitializing = false;
        RefreshLiveTelemetry();
        Loaded += (_, _) => PlayStartupLogoAnimation();

        // Auto-attempt virtual controller creation asynchronously off the WPF STA thread
        var probe = _gamepadManager.ProbeSelectedBackend();
        if (probe.IsDriverInstalled && (!probe.RequiresElevationToOperate || probe.IsProcessElevated))
        {
            _ = Task.Run(() =>
            {
                var (_, msg) = _gamepadManager.ConnectVirtualController();
                _networkReceiver.Log(msg);
                Dispatcher.InvokeAsync(RefreshLiveTelemetry);
            });
        }
    }

    private void PlayStartupLogoAnimation()
    {
        var easeOut = new CubicEase { EasingMode = EasingMode.EaseOut };
        var fadeIn = new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(380)) { EasingFunction = easeOut };
        var scaleIn = new DoubleAnimation(0.88, 1.0, TimeSpan.FromMilliseconds(440)) { EasingFunction = easeOut };

        SplashLogoImage.BeginAnimation(OpacityProperty, fadeIn);
        SplashSubtitle.BeginAnimation(OpacityProperty, fadeIn);
        SplashLogoScale.BeginAnimation(ScaleTransform.ScaleXProperty, scaleIn);
        SplashLogoScale.BeginAnimation(ScaleTransform.ScaleYProperty, scaleIn);

        var fadeOut = new DoubleAnimation(1, 0, TimeSpan.FromMilliseconds(320))
        {
            BeginTime = TimeSpan.FromMilliseconds(720),
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseInOut }
        };
        fadeOut.Completed += (_, _) => StartupSplashOverlay.Visibility = Visibility.Collapsed;
        StartupSplashOverlay.BeginAnimation(OpacityProperty, fadeOut);
    }

    private void BuildTesterButtonGrid()
    {
        var items = new (XboxButtons Flag, string Label)[]
        {
            (XboxButtons.A, "A"),
            (XboxButtons.B, "B"),
            (XboxButtons.X, "X"),
            (XboxButtons.Y, "Y"),
            (XboxButtons.LeftShoulder, "LB"),
            (XboxButtons.RightShoulder, "RB"),
            (XboxButtons.Start, "START"),
            (XboxButtons.Back, "VIEW"),
            (XboxButtons.LeftThumb, "LS"),
            (XboxButtons.RightThumb, "RS"),
            (XboxButtons.DPadUp, "UP"),
            (XboxButtons.DPadDown, "DOWN"),
            (XboxButtons.DPadLeft, "LEFT"),
            (XboxButtons.DPadRight, "RIGHT"),
        };

        foreach (var (flag, label) in items)
        {
            var badge = new Border
            {
                Width = 66,
                Height = 32,
                Margin = new Thickness(4),
                CornerRadius = new CornerRadius(6),
                Background = new SolidColorBrush(Color.FromRgb(25, 28, 35)),
                BorderBrush = new SolidColorBrush(Color.FromRgb(42, 47, 58)),
                BorderThickness = new Thickness(1),
                Child = new TextBlock
                {
                    Text = label,
                    FontSize = 11,
                    FontWeight = FontWeights.Bold,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Foreground = new SolidColorBrush(Color.FromRgb(180, 188, 202)),
                },
            };
            _testerButtonBadges[flag] = badge;
            TesterButtonsPanel.Children.Add(badge);
        }
    }

    private void LoadInitialPreferences()
    {
        DiscoveryCheckBox.IsChecked = _settingsService.Current.DiscoveryBroadcastEnabled;
        StartupCheckBox.IsChecked = _settingsService.Current.LaunchAtStartup;
        TargetHzSlider.Value = Math.Clamp(_settingsService.Current.TargetUpdateHz, 60, 120);
        TargetHzLabel.Text = $"{(int)TargetHzSlider.Value} Hz";

        BackendSelector.SelectedIndex = _gamepadManager.SelectedBackendKind == VirtualGamepadBackendKind.ViGEmBus ? 1 : 0;
        SidebarPrivilegeText.Text = DriverDiagnostics.IsCurrentProcessElevated()
            ? "Privilege: Administrator"
            : "Privilege: Standard User";
    }

    private void RefreshLiveTelemetry()
    {
        var padSnap = _gamepadManager.CaptureSnapshot();
        var netSnap = _networkReceiver.CaptureSnapshot();

        // Sidebar & Header
        SidebarBackendText.Text = $"Backend: {padSnap.ActiveBackend}";
        TopBannerStatus.Text = padSnap.StatusMessage;
        ElevateHeaderButton.Visibility = (!padSnap.IsProcessElevated && padSnap.ActiveBackend == VirtualGamepadBackendKind.HidMaestro)
            ? Visibility.Visible
            : Visibility.Collapsed;
        QuickConnectControllerButton.Content = padSnap.IsControllerConnected
            ? "Disconnect Virtual Xbox"
            : "Connect Virtual Xbox";

        // Alert banner when driver missing or elevation needed (never hide real failures)
        if (padSnap.HealthState == VirtualGamepadHealthState.Connected)
        {
            DashboardAlertBanner.Visibility = Visibility.Collapsed;
        }
        else
        {
            DashboardAlertBanner.Visibility = Visibility.Visible;
            DashboardAlertTitle.Text = padSnap.HealthState switch
            {
                VirtualGamepadHealthState.DriverMissing => "Virtual Gamepad Driver Not Installed",
                VirtualGamepadHealthState.ElevationRequired => "Administrator Elevation Required for HIDMaestro",
                VirtualGamepadHealthState.Error => "Virtual Controller Driver Error",
                _ => "Virtual Xbox Controller Disconnected",
            };
            DashboardAlertBody.Text = padSnap.StatusMessage;
        }

        // Dashboard Cards
        DashPhoneStatus.Text = netSnap.IsClientConnected ? "Connected" : "Offline";
        DashPhoneDetails.Text = netSnap.IsClientConnected
            ? $"{netSnap.ConnectedDeviceName} ({netSnap.ConnectedDeviceIp})"
            : "Waiting for paired Android phone";

        DashControllerStatus.Text = padSnap.IsControllerConnected
            ? (padSnap.LiveXInputReading is { IsConnected: true } ? "Active (XInput Verified)" : "Created (No XInput Slot!)")
            : "Not Connected";
        DashXInputSlot.Text = padSnap.LiveXInputReading is { IsConnected: true } xi
            ? $"XInput Slot #{xi.SlotIndex + 1} • Packet #{xi.PacketNumber}"
            : "Windows XInput slot not active";

        DashProfileName.Text = _settingsService.ActiveProfileId.ToString();
        DashInputHz.Text = $"{netSnap.InputUpdateHz:F1} Hz";
        DashPacketCounts.Text = $"Accepted: {netSnap.PacketsAccepted} • Rejected: {netSnap.PacketsRejected}";
        DashQuality.Text = netSnap.ConnectionQuality;

        var driverProbe = _gamepadManager.ProbeSelectedBackend();
        DashDriverStatus.Text = driverProbe.IsDriverInstalled ? "Installed" : "Not Installed";
        DashDriverVersion.Text = driverProbe.DriverVersion;

        // Live XInput Tester View (reads actual Windows XInputGetState output!)
        if (padSnap.LiveXInputReading is { IsConnected: true } reading)
        {
            TesterXInputStatus.Text = $"LIVE XINPUT SLOT #{reading.SlotIndex + 1} (VERIFIED BY WINDOWS)";
            TesterXInputStatus.Foreground = (Brush)FindResource("StatusOk");
            RenderTesterState(reading.State);
        }
        else
        {
            TesterXInputStatus.Text = "NO XINPUT CONTROLLER DETECTED BY WINDOWS";
            TesterXInputStatus.Foreground = (Brush)FindResource("StatusWarn");
            RenderTesterState(XInputGamepadState.Neutral);
        }

        var last = padSnap.LastSubmittedState;
        TesterRawComparisonText.Text =
            $"Last Driver Submit -> LX:{last.LeftStickX} LY:{last.LeftStickY} RX:{last.RightStickX} RY:{last.RightStickY} LT:{last.LeftTrigger} RT:{last.RightTrigger} Btns:0x{(ushort)last.Buttons:X4}";
    }

    private void RenderTesterState(XInputGamepadState state)
    {
        double lxNorm = state.LeftStickX / 32768.0;
        double lyNorm = state.LeftStickY / 32768.0;
        Canvas.SetLeft(TesterLeftDot, 71 + lxNorm * 66);
        Canvas.SetTop(TesterLeftDot, 71 - lyNorm * 66);
        TesterLeftStickText.Text = $"LX: {state.LeftStickX}   LY: {state.LeftStickY}";

        double rxNorm = state.RightStickX / 32768.0;
        double ryNorm = state.RightStickY / 32768.0;
        Canvas.SetLeft(TesterRightDot, 71 + rxNorm * 66);
        Canvas.SetTop(TesterRightDot, 71 - ryNorm * 66);
        TesterRightStickText.Text = $"RX: {state.RightStickX}   RY: {state.RightStickY}";

        TesterLtBar.Value = state.LeftTrigger;
        TesterLtText.Text = $"{state.LeftTrigger} / 255 ({state.LeftTrigger * 100 / 255}%)";

        TesterRtBar.Value = state.RightTrigger;
        TesterRtText.Text = $"{state.RightTrigger} / 255 ({state.RightTrigger * 100 / 255}%)";

        foreach (var (flag, badge) in _testerButtonBadges)
        {
            bool pressed = state.Buttons.HasFlag(flag);
            badge.Background = pressed
                ? new SolidColorBrush(Color.FromRgb(236, 239, 244))
                : new SolidColorBrush(Color.FromRgb(25, 28, 35));
            if (badge.Child is TextBlock tb)
            {
                tb.Foreground = pressed
                    ? new SolidColorBrush(Color.FromRgb(9, 10, 13))
                    : new SolidColorBrush(Color.FromRgb(180, 188, 202));
            }
        }
    }

    private void OnNavSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isInitializing) return;
        int idx = NavList.SelectedIndex;
        DashboardView.Visibility = idx == 0 ? Visibility.Visible : Visibility.Collapsed;
        TesterView.Visibility = idx == 1 ? Visibility.Visible : Visibility.Collapsed;
        ProfilesView.Visibility = idx == 2 ? Visibility.Visible : Visibility.Collapsed;
        PairingView.Visibility = idx == 3 ? Visibility.Visible : Visibility.Collapsed;
        SettingsView.Visibility = idx == 4 ? Visibility.Visible : Visibility.Collapsed;

        if (idx == 3) RefreshQrAndPairingPanel();
        if (idx == 4) RefreshDiagnosticsText();
    }

    private void OnOpenDriverTabClick(object sender, RoutedEventArgs e)
    {
        NavList.SelectedIndex = 4;
    }

    private async void OnToggleVirtualControllerClick(object sender, RoutedEventArgs e)
    {
        var snap = _gamepadManager.CaptureSnapshot();
        if (snap.IsControllerConnected)
        {
            _gamepadManager.DisconnectVirtualController();
            _networkReceiver.Log("Virtual controller disconnected by user.");
            RefreshLiveTelemetry();
            return;
        }

        QuickConnectControllerButton.IsEnabled = false;
        QuickConnectControllerButton.Content = "Connecting...";
        try
        {
            var (ok, msg) = await Task.Run(() => _gamepadManager.ConnectVirtualController());
            _networkReceiver.Log(msg);
            if (!ok)
            {
                MessageBox.Show(
                    this,
                    $"{msg}\n\nTip: If HIDMaestro PnP creation fails on this PC, open 'Settings & Drivers', switch the dropdown to 'ViGEmBus v1.22.0', and install it with consent.",
                    "Virtual Controller Unavailable",
                    MessageBoxButton.OK,
                    MessageBoxImage.Warning);
            }
        }
        finally
        {
            QuickConnectControllerButton.IsEnabled = true;
            RefreshLiveTelemetry();
        }
    }

    private void OnRestartAsAdminClick(object sender, RoutedEventArgs e)
    {
        if (DriverDiagnostics.RestartElevated())
        {
            Close();
        }
        else
        {
            MessageBox.Show(this, "UAC elevation was cancelled or failed.", "Elevation", MessageBoxButton.OK, MessageBoxImage.Information);
        }
    }

    private async void OnSelectProfileClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is string slug)
        {
            var next = ControlFraming.ParseProfileId(slug);
            _settingsService.ActiveProfileId = next;
            _networkReceiver.Log($"Profile changed on Windows to {next}.");
            await _networkReceiver.NotifyProfileChangedAsync(next);
            RefreshLiveTelemetry();
        }
    }

    private void OnRemoteProfileChanged(ControllerProfileId profile)
    {
        Dispatcher.InvokeAsync(RefreshLiveTelemetry);
    }

    private void RefreshQrAndPairingPanel()
    {
        PairingPinText.Text = _pairingService.CurrentPin;
        var ips = PairingService.GetLocalIpv4Addresses();
        LocalIpsText.Text = ips.Length > 0
            ? $"Local IPv4 Addresses (Wi-Fi / USB RNDIS): {string.Join(", ", ips)} | Ports TCP:{_settingsService.Current.ControlPort} UDP:{_settingsService.Current.InputPort}"
            : "No active LAN/USB IPv4 adapter detected.";

        PairedDevicesList.ItemsSource = _pairingService.GetPairedDevices();

        try
        {
            var payload = _pairingService.BuildQrPayloadJson(
                _settingsService.Current.ControlPort,
                _settingsService.Current.InputPort);
            using var gen = new QRCodeGenerator();
            using var data = gen.CreateQrCode(payload, QRCodeGenerator.ECCLevel.M);
            var png = new PngByteQRCode(data);
            var bytes = png.GetGraphic(8);
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.StreamSource = new MemoryStream(bytes);
            bmp.EndInit();
            QrCodeImage.Source = bmp;
        }
        catch
        {
            QrCodeImage.Source = null;
        }
    }

    private void OnRegeneratePinClick(object sender, RoutedEventArgs e)
    {
        _pairingService.RegeneratePin();
        RefreshQrAndPairingPanel();
    }

    private void OnCopyQrJsonClick(object sender, RoutedEventArgs e)
    {
        var json = _pairingService.BuildQrPayloadJson(
            _settingsService.Current.ControlPort,
            _settingsService.Current.InputPort);
        Clipboard.SetText(json);
        _networkReceiver.Log("Copied QR pairing JSON payload to clipboard.");
    }

    private void OnRevokeDeviceClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is string deviceId)
        {
            _pairingService.RevokeDevice(deviceId);
            RefreshQrAndPairingPanel();
            _networkReceiver.Log($"Revoked paired device {deviceId}.");
        }
    }

    private void OnOpenFirewallClick(object sender, RoutedEventArgs e)
    {
        var confirm = MessageBox.Show(
            this,
            $"Allow inbound local network traffic for KORE Host on TCP {_settingsService.Current.ControlPort}, UDP {_settingsService.Current.InputPort}, and UDP {_settingsService.Current.DiscoveryPort}?\n\nThis will trigger a Windows UAC administrator prompt.",
            "Explicit Firewall Permission",
            MessageBoxButton.YesNo,
            MessageBoxImage.Question);

        if (confirm != MessageBoxResult.Yes) return;

        var cPort = _settingsService.Current.ControlPort;
        var iPort = _settingsService.Current.InputPort;
        var dPort = _settingsService.Current.DiscoveryPort;
        var cmd =
            $"netsh advfirewall firewall add rule name=\"KoreHost_TCP\" dir=in action=allow protocol=TCP localport={cPort} profile=private,public & " +
            $"netsh advfirewall firewall add rule name=\"KoreHost_UDP\" dir=in action=allow protocol=UDP localport={iPort},{dPort} profile=private,public";

        try
        {
            Process.Start(new ProcessStartInfo("cmd.exe", $"/c {cmd}")
            {
                UseShellExecute = true,
                Verb = "runas",
            });
            _networkReceiver.Log("Launched elevated Windows Firewall rule setup.");
        }
        catch (Exception ex)
        {
            _networkReceiver.Log($"Firewall setup cancelled/failed: {ex.Message}");
        }
    }

    private void OnBackendSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isInitializing) return;
        if (BackendSelector.SelectedItem is ComboBoxItem item && item.Tag is string tag)
        {
            var kind = tag == "ViGEmBus" ? VirtualGamepadBackendKind.ViGEmBus : VirtualGamepadBackendKind.HidMaestro;
            _gamepadManager.SelectBackend(kind);
            _settingsService.Current.PreferredBackend = kind;
            _settingsService.Save();
            RefreshDiagnosticsText();
            RefreshLiveTelemetry();
        }
    }

    private async void OnInstallDriverClick(object sender, RoutedEventArgs e)
    {
        var kind = _gamepadManager.SelectedBackendKind;
        var req = _gamepadManager.GetInstallConsentInfo(kind);
        if (req == null) return;

        var dlg = new DriverConsentDialog(req) { Owner = this };
        if (dlg.ShowDialog() != true || !dlg.UserConsented)
        {
            _networkReceiver.Log("Driver installation cancelled (no explicit user consent).");
            return;
        }

        _networkReceiver.Log($"Starting user-consented installation for {kind}...");
        var res = await _gamepadManager.InstallDriverWithConsentAsync(kind, userExplicitlyConsented: true);
        _networkReceiver.Log(res.Message);
        RefreshDiagnosticsText();
        RefreshLiveTelemetry();

        MessageBox.Show(
            this,
            res.Message,
            res.Succeeded ? "Driver Installation Complete" : "Driver Installation",
            MessageBoxButton.OK,
            res.Succeeded ? MessageBoxImage.Information : MessageBoxImage.Warning);
    }

    private void OnRefreshDiagnosticsClick(object sender, RoutedEventArgs e)
    {
        RefreshDiagnosticsText();
        RefreshLiveTelemetry();
    }

    private void RefreshDiagnosticsText()
    {
        var diag = DriverDiagnostics.ProbeSystem();
        var probe = _gamepadManager.ProbeSelectedBackend();
        var slots = XInputReader.ReadAllSlots();
        var activeSlots = slots.Where(s => s.IsConnected).Select(s => $"#{s.SlotIndex + 1}").ToArray();

        DriverDiagSummary.Text =
            $"Selected Backend: {_gamepadManager.SelectedBackendKind}\n" +
            $"Status: {probe.StatusMessage}\n" +
            $"Note: {probe.MaintenanceNotice}\n" +
            $"OS: {diag.OsDescription} (64-bit: {diag.Is64BitOs}) • Elevated: {diag.IsProcessElevated}\n" +
            $"HIDMaestro Staged: {diag.IsHidMaestroDriverStaged} ({diag.HidMaestroInfDetails ?? "none"}) • Cert Trusted: {diag.IsHidMaestroCertTrusted}\n" +
            $"ViGEmBus Installed: {diag.IsViGEmBusInstalled} ({diag.ViGEmBusVersion ?? "none"}) • Service Running: {diag.IsViGEmServiceRunning}\n" +
            $"Live Windows XInput Slots: {(activeSlots.Length > 0 ? string.Join(", ", activeSlots) : "None detected")}";
    }

    private void OnHostPreferenceChanged(object sender, RoutedEventArgs e)
    {
        if (_isInitializing) return;
        _settingsService.Current.DiscoveryBroadcastEnabled = DiscoveryCheckBox.IsChecked == true;
        _settingsService.Current.LaunchAtStartup = StartupCheckBox.IsChecked == true;
        _settingsService.Save();
    }

    private void OnTargetHzChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (_isInitializing || TargetHzLabel == null) return;
        int hz = (int)e.NewValue;
        TargetHzLabel.Text = $"{hz} Hz";
        _settingsService.Current.TargetUpdateHz = hz;
        _settingsService.Save();
    }

    private void RefreshLogBox()
    {
        LogTextBox.Text = string.Join(Environment.NewLine, _networkReceiver.RecentLogs);
        LogTextBox.ScrollToEnd();
    }

    private void OnWindowClosing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        _uiTimer.Stop();
        _networkReceiver.Dispose();
        _gamepadManager.Dispose();
    }
}
