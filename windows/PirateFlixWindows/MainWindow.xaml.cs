using System;
using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using Microsoft.Web.WebView2.Core;
using PirateFlixWindows.Models;

namespace PirateFlixWindows;

public partial class MainWindow : Window
{
    private const string VirtualHost = "app.pinceflix.local";
    private const string RemoteFallbackUrl = "https://b8df8ty7fw-art.github.io/PirateFlix/";

    private bool _isFullscreen;
    private WindowStyle _prevStyle = WindowStyle.SingleBorderWindow;
    private WindowState _prevState = WindowState.Normal;
    private ResizeMode _prevResize = ResizeMode.CanResize;
    private bool _isUpdating;

    [DllImport("dwmapi.dll", PreserveSig = true)]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    public MainWindow()
    {
        InitializeComponent();
        WebView.DefaultBackgroundColor = System.Drawing.Color.FromArgb(255, 11, 11, 15);
        SourceInitialized += (_, _) => EnableDarkTitleBar();
        Loaded += async (_, _) => await InitWebViewAsync();

        NativePlayer.RequestClose += CloseNativePlayerView;
        NativePlayer.RequestToggleFullscreen += ToggleFullscreen;
        NativePlayer.BridgeEvent += SendEventToWeb;
    }

    private void EnableDarkTitleBar()
    {
        try
        {
            var hwnd = new WindowInteropHelper(this).Handle;
            var useDark = 1;
            _ = DwmSetWindowAttribute(hwnd, 20, ref useDark, sizeof(int));
            _ = DwmSetWindowAttribute(hwnd, 19, ref useDark, sizeof(int));
        }
        catch { }
    }

    private async Task InitWebViewAsync()
    {
        try
        {
            var userDataDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Pinceflix",
                "WebView2"
            );
            Directory.CreateDirectory(userDataDir);

            var env = await CoreWebView2Environment.CreateAsync(null, userDataDir);
            await WebView.EnsureCoreWebView2Async(env);

            var core = WebView.CoreWebView2;
            core.Settings.AreDefaultContextMenusEnabled = false;
            core.Settings.AreDevToolsEnabled = false;
            core.Settings.IsStatusBarEnabled = false;
            core.Settings.IsZoomControlEnabled = false;
            core.Settings.IsBuiltInErrorPageEnabled = true;

            await core.AddScriptToExecuteOnDocumentCreatedAsync(
                $"window.PIRATEFLIX_DESKTOP = window.PINCEFLIX_DESKTOP = {{ platform: 'windows', version: '{App.AppVersion}', hasNativeVlc: true }};"
            );

            core.WebMessageReceived += Core_WebMessageReceived;
            core.NavigationStarting += Core_NavigationStarting;
            core.NavigationCompleted += (_, _) =>
            {
                SplashOverlay.Visibility = Visibility.Collapsed;
            };
            core.ContainsFullScreenElementChanged += (_, _) =>
            {
                if (core.ContainsFullScreenElement && !_isFullscreen) ToggleFullscreen();
                else if (!core.ContainsFullScreenElement && _isFullscreen && NativePlayer.Visibility != Visibility.Visible) ToggleFullscreen();
            };

            var wwwroot = Path.Combine(AppContext.BaseDirectory, "wwwroot");
            if (Directory.Exists(wwwroot) && File.Exists(Path.Combine(wwwroot, "index.html")))
            {
                core.SetVirtualHostNameToFolderMapping(
                    VirtualHost,
                    wwwroot,
                    CoreWebView2HostResourceAccessKind.Allow
                );
                core.Navigate($"https://{VirtualHost}/index.html?desktop=win&v={App.AppVersion}");
            }
            else
            {
                core.Navigate($"{RemoteFallbackUrl}?desktop=win&v={App.AppVersion}");
            }
        }
        catch (Exception ex)
        {
            App.LogCrash(ex);
            SplashStatus.Text = "WebView2 introuvable. Installez Microsoft Edge WebView2 Runtime ou vérifiez votre connexion.";
        }
    }

    private static readonly Regex PrivateHostRx = new(
        @"^(?:localhost|0\.0\.0\.0|127\.|10\.|192\.168\.|169\.254\.|172\.(?:1[6-9]|2\d|3[01])\.|\[?::1\]?|\[?::ffff:|\[?fc[0-9a-f]{2}:|\[?fd[0-9a-f]{2}:|\[?fe80:|metadata\.google\.internal$|.*\.local$|.*\.internal$|\d+$|0x[0-9a-f]+$)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex DangerousExtRx = new(
        @"\.(?:torrent|exe|msi|apk|dmg|pkg|bat|cmd|sh|scr|vbs|jar|iso|dll|com|zip|rar|7z|tar|gz|php|html|htm|svg)(?:$|[?#])",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static bool IsSafeMediaUrl(string? rawUrl, bool allowHttp)
    {
        if (string.IsNullOrWhiteSpace(rawUrl) || rawUrl.Length > 4096) return false;
        var trimmed = rawUrl.Trim();
        if (trimmed.Contains("btih:", StringComparison.OrdinalIgnoreCase) ||
            trimmed.StartsWith("magnet:", StringComparison.OrdinalIgnoreCase)) return false;
        if (!Uri.TryCreate(trimmed, UriKind.Absolute, out var uri)) return false;
        var isHttps = uri.Scheme.Equals(Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase);
        var isHttp = uri.Scheme.Equals(Uri.UriSchemeHttp, StringComparison.OrdinalIgnoreCase);
        if (allowHttp ? !(isHttps || isHttp) : !isHttps) return false;
        var host = uri.Host ?? "";
        if (string.IsNullOrEmpty(host) || PrivateHostRx.IsMatch(host)) return false;
        if (DangerousExtRx.IsMatch(uri.AbsolutePath ?? "")) return false;
        return true;
    }

    private void Core_NavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs e)
    {
        if (!Uri.TryCreate(e.Uri, UriKind.Absolute, out var uri))
        {
            e.Cancel = true;
            return;
        }
        var host = (uri.Host ?? "").ToLowerInvariant();
        var allowed = uri.Scheme.Equals(Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase) &&
            (host == VirtualHost ||
             (host == "b8df8ty7fw-art.github.io" && uri.AbsolutePath.StartsWith("/Pinceflix", StringComparison.OrdinalIgnoreCase)));
        if (!allowed)
        {
            e.Cancel = true;
        }
    }

    private void Core_WebMessageReceived(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        try
        {
            var json = e.WebMessageAsJson;
            var env = JsonSerializer.Deserialize<BridgeMessageEnvelope>(json);
            if (env == null || string.IsNullOrWhiteSpace(env.Type)) return;

            Dispatcher.BeginInvoke(() =>
            {
                switch (env.Type)
                {
                    case "nativePlay":
                        if (env.Payload != null && env.Payload.Streams.Count > 0)
                        {
                            var allowHttp = env.Payload.IsLiveTv;
                            env.Payload.Streams = env.Payload.Streams.FindAll(s => IsSafeMediaUrl(s.Url, allowHttp));
                            if (env.Payload.Streams.Count > 0)
                            {
                                env.Payload.StartIndex = Math.Clamp(env.Payload.StartIndex, 0, env.Payload.Streams.Count - 1);
                                OpenNativePlayerView(env.Payload);
                            }
                        }
                        break;
                    case "closeNativePlayer":
                        CloseNativePlayerView();
                        break;
                    case "toggleFullscreen":
                        ToggleFullscreen();
                        break;
                    case "prewarmDirectUrl":
                        if (!string.IsNullOrWhiteSpace(env.Url) && IsSafeMediaUrl(env.Url, allowHttp: false))
                        {
                            Services.StreamRedirectResolver.PreResolveInBackground(env.Url);
                        }
                        break;
                    case "installWindowsUpdate":
                        if (!string.IsNullOrWhiteSpace(env.Url))
                        {
                            _ = DownloadAndInstallUpdateAsync(env.Url, env.Version ?? "");
                        }
                        break;
                    case "themeChanged":
                        ApplyDesktopTheme(env.Theme);
                        break;
                }
            });
        }
        catch (Exception ex)
        {
            App.LogCrash(ex);
        }
    }

    private void ApplyDesktopTheme(string? theme)
    {
        var isPince = string.Equals(theme, "pinceflix", StringComparison.OrdinalIgnoreCase);
        Title = isPince ? "Pinceflix" : "PirateFlix";
        UpdateTitleText.Text = isPince ? "Mise à jour Pinceflix Windows" : "Mise à jour PirateFlix Windows";
        Application.Current.Resources["PirateFlixBg"] = new System.Windows.Media.SolidColorBrush(
            isPince ? System.Windows.Media.Color.FromRgb(11, 11, 15) : System.Windows.Media.Color.FromRgb(6, 11, 17));
        Application.Current.Resources["PirateFlixSurface"] = new System.Windows.Media.SolidColorBrush(
            isPince ? System.Windows.Media.Color.FromRgb(22, 22, 31) : System.Windows.Media.Color.FromRgb(14, 23, 34));
        Application.Current.Resources["PirateFlixAccent"] = new System.Windows.Media.SolidColorBrush(
            isPince ? System.Windows.Media.Color.FromRgb(229, 9, 20) : System.Windows.Media.Color.FromRgb(59, 130, 166));
    }

    private void OpenNativePlayerView(NativePlayPayload payload)
    {
        WebView.Visibility = Visibility.Collapsed;
        NativePlayer.Visibility = Visibility.Visible;
        NativePlayer.StartPlayback(payload);
    }

    private void CloseNativePlayerView()
    {
        NativePlayer.StopPlayback(notifyWeb: false);
        NativePlayer.Visibility = Visibility.Collapsed;
        WebView.Visibility = Visibility.Visible;
        WebView.Focus();
    }

    private void SendEventToWeb(string eventType, object data)
    {
        try
        {
            if (WebView.CoreWebView2 == null) return;
            var payloadJson = JsonSerializer.Serialize(new { type = eventType, data });
            WebView.CoreWebView2.PostWebMessageAsJson(payloadJson);
        }
        catch { }
    }

    private void ToggleFullscreen()
    {
        if (!_isFullscreen)
        {
            _prevStyle = WindowStyle;
            _prevState = WindowState;
            _prevResize = ResizeMode;
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            WindowState = WindowState.Maximized;
            _isFullscreen = true;
        }
        else
        {
            WindowStyle = _prevStyle;
            ResizeMode = _prevResize;
            WindowState = _prevState;
            _isFullscreen = false;
        }
    }

    private async Task DownloadAndInstallUpdateAsync(string url, string version)
    {
        if (_isUpdating) return;
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            uri.Scheme != Uri.UriSchemeHttps ||
            !uri.Host.Equals("github.com", StringComparison.OrdinalIgnoreCase) ||
            !uri.AbsolutePath.StartsWith("/b8df8ty7fw-art/PirateFlix/releases/", StringComparison.OrdinalIgnoreCase))
        {
            return;
        }
        var safeVersion = Regex.Replace(version ?? "latest", @"[^0-9A-Za-z._\-]", "");
        if (string.IsNullOrWhiteSpace(safeVersion)) safeVersion = "latest";

        _isUpdating = true;
        UpdateOverlay.Visibility = Visibility.Visible;
        UpdateProgress.Value = 0;
        UpdateStatusText.Text = $"Téléchargement de PirateFlix v{safeVersion} pour Windows...";

        try
        {
            var tempExe = Path.Combine(Path.GetTempPath(), $"PirateFlix-Windows-Setup-{safeVersion}.exe");
            using var client = new HttpClient { Timeout = TimeSpan.FromMinutes(5) };
            client.DefaultRequestHeaders.UserAgent.ParseAdd($"PirateFlixWindows/{App.AppVersion}");

            using var resp = await client.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead);
            resp.EnsureSuccessStatusCode();
            var total = resp.Content.Headers.ContentLength ?? -1L;

            await using (var src = await resp.Content.ReadAsStreamAsync())
            await using (var dst = File.Create(tempExe))
            {
                var buf = new byte[81920];
                long readTotal = 0;
                int n;
                while ((n = await src.ReadAsync(buf)) > 0)
                {
                    await dst.WriteAsync(buf.AsMemory(0, n));
                    readTotal += n;
                    if (total > 0)
                    {
                        var pct = Math.Min(100, (readTotal * 100.0) / total);
                        UpdateProgress.Value = pct;
                        UpdateStatusText.Text = $"Téléchargement de PirateFlix v{version}... {pct:F0} %";
                    }
                }
            }

            UpdateStatusText.Text = "Installation en cours — PirateFlix va redémarrer automatiquement...";
            Process.Start(new ProcessStartInfo
            {
                FileName = tempExe,
                Arguments = "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS",
                UseShellExecute = true
            });
            await Task.Delay(600);
            Application.Current.Shutdown();
        }
        catch (Exception ex)
        {
            App.LogCrash(ex);
            UpdateStatusText.Text = $"Erreur de mise à jour : {ex.Message}";
            await Task.Delay(3000);
            UpdateOverlay.Visibility = Visibility.Collapsed;
            _isUpdating = false;
        }
    }

    private void MainWindow_PreviewKeyDown(object sender, KeyEventArgs e)
    {
        if (NativePlayer.Visibility == Visibility.Visible)
        {
            NativePlayer.HandleShortcutKey(e);
            return;
        }
        if (e.Key == Key.F11)
        {
            e.Handled = true;
            ToggleFullscreen();
        }
        else if (e.Key == Key.Escape && _isFullscreen)
        {
            e.Handled = true;
            ToggleFullscreen();
        }
    }

    private void MainWindow_PreviewKeyUp(object sender, KeyEventArgs e)
    {
        if (NativePlayer.Visibility == Visibility.Visible)
        {
            NativePlayer.HandleShortcutKeyUp(e);
        }
    }

    private void MainWindow_Closing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        NativePlayer.Dispose();
    }
}
