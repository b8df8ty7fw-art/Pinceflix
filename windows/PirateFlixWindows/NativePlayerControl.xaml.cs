using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using LibVLCSharp.Shared;
using LibVLCSharp.Shared.Structures;
using PirateFlixWindows.Models;
using PirateFlixWindows.Services;
using VlcMediaPlayer = LibVLCSharp.Shared.MediaPlayer;

namespace PirateFlixWindows;

public partial class NativePlayerControl : UserControl, IDisposable
{
    private LibVLC? _libVlc;
    private VlcMediaPlayer? _mediaPlayer;
    private Media? _currentMedia;
    private readonly NativeSubtitleVoiceEngine _voiceEngine = new();
    private string _activeExternalSubUrl = "";

    private NativePlayPayload? _payload;
    private int _currentStreamIdx;
    private readonly HashSet<int> _failedIndices = new();
    private string _activeLangMode = "vf";
    private bool _wantAudioDesc;
    private double _pendingStartSeconds;
    private bool _appliedInitialTrackSelection;
    private bool _isDraggingSeek;
    private bool _isClosing;
    private bool _isMuted;
    private int _lastVolume = 100;
    private DateTime _lastClickAt = DateTime.MinValue;
    private DateTime _lastProgressPushAt = DateTime.MinValue;

    private readonly DispatcherTimer _uiTimer;
    private readonly DispatcherTimer _hudHideTimer;
    private readonly DispatcherTimer _toastTimer;
    private readonly DispatcherTimer _failoverTimer;
    private readonly DispatcherTimer _holdSpeedTimer;
    private bool _isSpeedBoosting;
    private bool _mouseHoldTriggeredBoost;
    private float _holdSpeedRate = 2.0f;
    private bool _seekPreviewEnabled = true;

    public event Action<string, object>? BridgeEvent;
    public event Action? RequestClose;
    public event Action? RequestToggleFullscreen;

    public NativePlayerControl()
    {
        InitializeComponent();

        _uiTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(350) };
        _uiTimer.Tick += UiTimer_Tick;

        _hudHideTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3.6) };
        _hudHideTimer.Tick += (_, _) =>
        {
            _hudHideTimer.Stop();
            if (_mediaPlayer?.IsPlaying == true && AvDrawer.Visibility != Visibility.Visible && SourcesDrawer.Visibility != Visibility.Visible)
            {
                HudLayer.Visibility = Visibility.Collapsed;
                OverlayRoot.Cursor = Cursors.None;
            }
        };

        _toastTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1.8) };
        _toastTimer.Tick += (_, _) =>
        {
            _toastTimer.Stop();
            ToastBadge.Visibility = Visibility.Collapsed;
        };

        _failoverTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(13) };
        _failoverTimer.Tick += (_, _) =>
        {
            _failoverTimer.Stop();
            if (_isClosing || _mediaPlayer == null) return;
            if (!_mediaPlayer.IsPlaying && _mediaPlayer.Time < 500)
            {
                TryNextSourceOrNotify("délai dépassé");
            }
        };

        _holdSpeedTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(340) };
        _holdSpeedTimer.Tick += (_, _) =>
        {
            _holdSpeedTimer.Stop();
            if (_isClosing || _payload?.IsLiveTv == true) return;
            _mouseHoldTriggeredBoost = true;
            StartSpeedBoost();
        };
    }

    private void StartSpeedBoost()
    {
        if (_mediaPlayer == null || _payload?.IsLiveTv == true || _holdSpeedRate <= 1.05f || _isSpeedBoosting) return;
        _isSpeedBoosting = true;
        try { _mediaPlayer.SetRate(_holdSpeedRate); } catch { }
        var rateLabel = _holdSpeedRate % 1f == 0f ? $"{_holdSpeedRate:0}×" : $"{_holdSpeedRate:0.##}×".Replace('.', ',');
        SpeedBoostText.Text = $"⏩ {rateLabel}";
        SpeedBoostBadge.Visibility = Visibility.Visible;
    }

    private void StopSpeedBoost()
    {
        _holdSpeedTimer.Stop();
        if (!_isSpeedBoosting) return;
        _isSpeedBoosting = false;
        try { _mediaPlayer?.SetRate(1.0f); } catch { }
        SpeedBoostBadge.Visibility = Visibility.Collapsed;
    }

    private void EnsureVlcInitialized()
    {
        if (_libVlc != null && _mediaPlayer != null) return;

        _libVlc = new LibVLC(
            "--no-video-title-show",
            "--avcodec-hw=any",
            "--no-spdif",
            "--mmdevice-passthrough=0",
            "--a52-dynrng",
            "--dts-dynrng",
            "--network-caching=500",
            "--live-caching=800",
            "--file-caching=350",
            "--input-fast-seek",
            "--drop-late-frames",
            "--skip-frames",
            "--http-reconnect",
            "--sub-text-scale=105",
            "--quiet"
        );
        _mediaPlayer = new VlcMediaPlayer(_libVlc);
        _mediaPlayer.Volume = _lastVolume;
        _mediaPlayer.EnableMouseInput = false;
        _mediaPlayer.EnableKeyInput = false;

        _mediaPlayer.Playing += (_, _) => Dispatcher.BeginInvoke(() =>
        {
            _failoverTimer.Stop();
            var okUrl = _payload?.Streams.ElementAtOrDefault(_currentStreamIdx)?.Url;
            if (!string.IsNullOrWhiteSpace(okUrl))
            {
                BridgeEvent?.Invoke("streamHealth", new { ok = true, url = okUrl, reason = "playing" });
            }
            LoadingBadge.Visibility = Visibility.Collapsed;
            BtnPlayPause.Content = "⏸";
            if (_pendingStartSeconds >= 5 && _payload?.IsLiveTv != true && _mediaPlayer != null)
            {
                var seekMs = (long)(_pendingStartSeconds * 1000);
                _pendingStartSeconds = 0;
                if (_mediaPlayer.Length <= 0 || seekMs < _mediaPlayer.Length - 15000)
                {
                    _mediaPlayer.Time = seekMs;
                }
            }
            if (_payload?.IsLiveTv != true && !string.IsNullOrWhiteSpace(okUrl) && _mediaPlayer != null && _mediaPlayer.AudioDelay == 0)
            {
                var probeStreamUrl = okUrl;
                var gwBase = string.IsNullOrWhiteSpace(_payload?.GatewayUrl) ? "http://127.0.0.1:8787" : _payload.GatewayUrl.TrimEnd('/');
                _ = System.Threading.Tasks.Task.Run(async () =>
                {
                    try
                    {
                        using var hc = new System.Net.Http.HttpClient { Timeout = TimeSpan.FromSeconds(4.0) };
                        var resJson = await hc.GetStringAsync($"{gwBase}/probe/av-sync?url={Uri.EscapeDataString(probeStreamUrl)}");
                        using var doc = System.Text.Json.JsonDocument.Parse(resJson);
                        if (doc.RootElement.TryGetProperty("avOffsetMs", out var offEl) && offEl.TryGetInt32(out var offMs) && Math.Abs(offMs) >= 90 && Math.Abs(offMs) <= 2200)
                        {
                            _ = Dispatcher.BeginInvoke(() =>
                            {
                                if (_isClosing || _mediaPlayer == null || _mediaPlayer.AudioDelay != 0) return;
                                try
                                {
                                    _mediaPlayer.SetAudioDelay(-offMs * 1000L);
                                    ShowToast($"🔄 Synchro A/V auto ({(offMs > 0 ? "-" : "+")}{Math.Abs(offMs)} ms)");
                                }
                                catch { }
                            });
                        }
                    }
                    catch { }
                });
            }
            if (!_appliedInitialTrackSelection)
            {
                _appliedInitialTrackSelection = true;
                var delayed = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(450) };
                delayed.Tick += (_, _) =>
                {
                    delayed.Stop();
                    ApplyPreferredAudioAndSubtitleTracks();
                };
                delayed.Start();
            }
            ResetHudHideTimer();
        });

        _mediaPlayer.Paused += (_, _) => Dispatcher.BeginInvoke(() =>
        {
            BtnPlayPause.Content = "▶";
            ShowHud(autoHide: false);
            EmitProgressNow(force: true);
        });

        _mediaPlayer.Buffering += (_, args) => Dispatcher.BeginInvoke(() =>
        {
            if (args.Cache < 99.5f)
            {
                LoadingText.Text = $"Mise en mémoire tampon ({Math.Round(args.Cache)} %)...";
                LoadingBadge.Visibility = Visibility.Visible;
            }
            else
            {
                LoadingBadge.Visibility = Visibility.Collapsed;
            }
        });

        _mediaPlayer.EndReached += (_, _) => Dispatcher.BeginInvoke(() =>
        {
            if (_isAdvancingEpisode) return;
            _failoverTimer.Stop();
            _uiTimer.Stop();
            EmitProgressNow(force: true);
            BridgeEvent?.Invoke("ended", new { });
            if (!string.IsNullOrWhiteSpace(_payload?.NextEpisodeTitle))
            {
                _isAdvancingEpisode = true;
                BridgeEvent?.Invoke("nextEpisode", new { });
            }
            else
            {
                ClosePlayerInternal();
            }
        });

        _mediaPlayer.EncounteredError += (_, _) => Dispatcher.BeginInvoke(() =>
        {
            _failoverTimer.Stop();
            if (!_isClosing)
            {
                TryNextSourceOrNotify("erreur de lecture");
            }
        });

        VlcVideoView.MediaPlayer = _mediaPlayer;
    }

    private bool _isAdvancingEpisode;

    private static bool IsFrenchOriginalIso(string? iso)
    {
        var c = (iso ?? "").Trim().ToLowerInvariant();
        return c == "fr" || c == "fre" || c == "fra" || c.StartsWith("fr-");
    }

    public void StartPlayback(NativePlayPayload payload)
    {
        EnsureVlcInitialized();
        _isClosing = false;
        _isAdvancingEpisode = false;
        _payload = payload;
        _failedIndices.Clear();
        var isFrenchOriginal = !payload.IsLiveTv && IsFrenchOriginalIso(payload.OrigLang);
        _activeLangMode = (isFrenchOriginal || payload.WantAudioDesc)
            ? "vf"
            : (string.Equals(payload.LangMode, "vostfr", StringComparison.OrdinalIgnoreCase) ? "vostfr" : "vf");
        _wantAudioDesc = payload.WantAudioDesc;
        _pendingStartSeconds = payload.StartSeconds;
        _activeExternalSubUrl = "";

        _voiceEngine.Clear();
        _voiceEngine.VoiceEnabled = isFrenchOriginal ? false : payload.VoiceStActive;
        _voiceEngine.VoiceName = string.IsNullOrWhiteSpace(payload.TtsVoice) ? "fr-FR-HenriNeural" : payload.TtsVoice;
        _voiceEngine.VoiceVolume = payload.TtsVolume > 0 ? payload.TtsVolume : 0.72;
        _voiceEngine.VoiceRate = payload.TtsRate > 0 ? payload.TtsRate : 1.05;
        _voiceEngine.GatewayBaseUrl = string.IsNullOrWhiteSpace(payload.GatewayUrl)
            ? "https://pinceflix-edge-gateway.pinceflix-ezio.workers.dev"
            : payload.GatewayUrl;
        SubtitleOverlayBorder.Visibility = Visibility.Collapsed;
        SubtitleOverlayText.Text = "";
        var subScale = payload.SubFontScale > 0.5 ? Math.Clamp(payload.SubFontScale, 0.75, 2.0) : 1.0;
        var subBgOp = Math.Clamp(payload.SubBgOpacity, 0.0, 1.0);
        var subTxtOp = payload.SubTextOpacity > 0.05 ? Math.Clamp(payload.SubTextOpacity, 0.3, 1.0) : 1.0;
        SubtitleOverlayText.FontSize = Math.Round(24.0 * subScale);
        SubtitleOverlayText.Opacity = subTxtOp;
        SubtitleOverlayBorder.Background = subBgOp > 0.01
            ? new SolidColorBrush(Color.FromArgb((byte)(subBgOp * 255), 0, 0, 0))
            : Brushes.Transparent;

        _holdSpeedRate = payload.HoldSpeedRate >= 1.2 ? (float)Math.Clamp(payload.HoldSpeedRate, 1.25, 3.0) : 1.0f;
        _seekPreviewEnabled = payload.SeekPreviewEnabled;
        StopSpeedBoost();
        SeekPreviewCard.Visibility = Visibility.Collapsed;
        if (!string.IsNullOrWhiteSpace(payload.BackdropUrl) && Uri.TryCreate(payload.BackdropUrl, UriKind.Absolute, out var bgUri))
        {
            try { SeekPreviewImg.Source = new System.Windows.Media.Imaging.BitmapImage(bgUri); } catch { SeekPreviewImg.Source = null; }
        }
        else
        {
            SeekPreviewImg.Source = null;
        }

        TxtTitle.Text = string.IsNullOrWhiteSpace(payload.Title) ? "PirateFlix" : payload.Title;
        TimelineRow.Visibility = payload.IsLiveTv ? Visibility.Collapsed : Visibility.Visible;
        BtnSeekBack.Visibility = payload.IsLiveTv ? Visibility.Collapsed : Visibility.Visible;
        BtnSeekFwd.Visibility = payload.IsLiveTv ? Visibility.Collapsed : Visibility.Visible;
        BtnVoiceToggle.Visibility = payload.IsLiveTv ? Visibility.Collapsed : Visibility.Visible;
        BtnLangToggle.Visibility = payload.IsLiveTv ? Visibility.Collapsed : Visibility.Visible;
        BtnNextEpisode.Visibility = (!payload.IsLiveTv && !string.IsNullOrWhiteSpace(payload.NextEpisodeTitle))
            ? Visibility.Visible
            : Visibility.Collapsed;
        BtnNextEpisode.ToolTip = payload.NextEpisodeTitle ?? "Épisode suivant";

        UpdateLangButtonLabel();
        UpdateVoiceButtonLabel();
        AvDrawer.Visibility = Visibility.Collapsed;
        SourcesDrawer.Visibility = Visibility.Collapsed;
        ShowHud(autoHide: false);

        var startIdx = payload.Streams.Count > 0 ? Math.Clamp(payload.StartIndex, 0, payload.Streams.Count - 1) : 0;
        PlayStreamIndex(startIdx);
        if (!payload.IsLiveTv && (_activeLangMode == "vostfr" || _voiceEngine.VoiceEnabled))
        {
            _ = LoadVoiceSubtitlesForCurrentStreamAsync();
        }
        _uiTimer.Start();
        Focus();
    }

    private void PlayStreamIndex(int idx)
    {
        if (_payload == null || _mediaPlayer == null || _libVlc == null) return;
        if (idx < 0 || idx >= _payload.Streams.Count)
        {
            ShowToast("Aucune source valide disponible");
            return;
        }

        var st = _payload.Streams[idx];
        if (!StreamSecurityShield.IsSafeStreamMeta(st.Url, st.Name, st.Description, _payload.IsLiveTv))
        {
            _failedIndices.Add(idx);
            TryNextSourceOrNotify("bloqué par le Bouclier Anti-P2P");
            return;
        }

        _currentStreamIdx = idx;
        _appliedInitialTrackSelection = false;
        _failoverTimer.Stop();

        LoadingText.Text = $"Lancement source #{idx + 1} (LibVLC matériel)...";
        LoadingBadge.Visibility = Visibility.Visible;
        TxtSubline.Text = $"Source #{idx + 1}/{_payload.Streams.Count} • {st.Name} • {(_wantAudioDesc ? "AD" : _activeLangMode.ToUpperInvariant())}";

        try
        {
            var directUrl = _payload.IsLiveTv ? st.Url : StreamRedirectResolver.GetCachedOrOriginal(st.Url);
            if (!_payload.IsLiveTv) StreamRedirectResolver.PreResolveInBackground(st.Url);
            _currentMedia?.Dispose();
            _currentMedia = new Media(_libVlc, new Uri(directUrl));
            _currentMedia.AddOption(":http-user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64) PirateFlix/" + App.AppVersion);
            if (_pendingStartSeconds >= 5 && !_payload.IsLiveTv)
            {
                _currentMedia.AddOption($":start-time={(int)_pendingStartSeconds}");
            }
            _mediaPlayer.Play(_currentMedia);
            _failoverTimer.Start();
        }
        catch (Exception ex)
        {
            App.LogCrash(ex);
            _failedIndices.Add(idx);
            TryNextSourceOrNotify("flux invalide");
        }
    }

    private void TryNextSourceOrNotify(string reason)
    {
        if (_payload == null || _isClosing) return;
        var failedUrl = _payload.Streams.ElementAtOrDefault(_currentStreamIdx)?.Url;
        if (!string.IsNullOrWhiteSpace(failedUrl))
        {
            BridgeEvent?.Invoke("streamHealth", new { ok = false, url = failedUrl, reason });
        }
        _failedIndices.Add(_currentStreamIdx);
        var nextIdx = -1;
        for (var i = 0; i < _payload.Streams.Count; i++)
        {
            if (_failedIndices.Contains(i)) continue;
            var cand = _payload.Streams[i];
            if (StreamSecurityShield.IsSafeStreamMeta(cand.Url, cand.Name, cand.Description, _payload.IsLiveTv))
            {
                nextIdx = i;
                break;
            }
        }
        if (nextIdx >= 0 && _failedIndices.Count < 8)
        {
            ShowToast($"Source #{_currentStreamIdx + 1} ({reason}) → source #{nextIdx + 1}");
            PlayStreamIndex(nextIdx);
        }
        else
        {
            LoadingBadge.Visibility = Visibility.Collapsed;
            ShowHud(autoHide: false);
            ShowToast("Impossible de lire ce flux — essayez une autre source");
        }
    }

    private void ApplyPreferredAudioAndSubtitleTracks()
    {
        if (_mediaPlayer == null || _payload == null || _payload.IsLiveTv) return;
        var audioTracks = (_mediaPlayer.AudioTrackDescription ?? Array.Empty<TrackDescription>())
            .Where(t => t.Id >= 0)
            .ToList();
        if (audioTracks.Count > 1)
        {
            TrackDescription? FindAudio(Func<TrackDescription, bool> pred) =>
                audioTracks.Cast<TrackDescription?>().FirstOrDefault(t => t.HasValue && pred(t.Value));

            TrackDescription? target = null;
            if (_wantAudioDesc)
            {
                target = FindAudio(t => IsFrenchTrack(t.Name) && IsAudioDescTrack(t.Name))
                         ?? FindAudio(t => IsFrenchTrack(t.Name));
            }
            else if (_activeLangMode == "vf")
            {
                target = FindAudio(t => IsFrenchTrack(t.Name) && !IsAudioDescTrack(t.Name))
                         ?? FindAudio(t => IsFrenchTrack(t.Name));
            }
            else
            {
                var orig = (_payload.OrigLang ?? "").ToLowerInvariant();
                if (!string.IsNullOrEmpty(orig))
                {
                    target = FindAudio(t => MatchesOrigLang(t.Name, orig) && !IsAudioDescTrack(t.Name));
                }
                target ??= FindAudio(t => !IsFrenchTrack(t.Name) && !IsAudioDescTrack(t.Name));
            }
            if (target.HasValue && _mediaPlayer.AudioTrack != target.Value.Id)
            {
                _mediaPlayer.SetAudioTrack(target.Value.Id);
            }
        }

        // Sous-titres : coupés en VF ou œuvre d'origine française (ex. Kaamelott) ou piste audio 100 % française, activés en français en VOSTFR !
        var allAudioFrenchOnly = audioTracks.Count > 0 && audioTracks.All(t => IsFrenchTrack(t.Name)) && string.IsNullOrWhiteSpace(_payload.OrigLang);
        if (_activeLangMode == "vf" || IsFrenchOriginalIso(_payload.OrigLang) || allAudioFrenchOnly)
        {
            _mediaPlayer.SetSpu(-1);
            _voiceEngine.VoiceEnabled = false;
        }
        else
        {
            var spuTracks = (_mediaPlayer.SpuDescription ?? Array.Empty<TrackDescription>())
                .Where(t => t.Id >= 0)
                .ToList();
            var frSub = spuTracks.FirstOrDefault(t => IsFrenchTrack(t.Name) && !IsForcedTrack(t.Name));
            if (frSub.Id > 0)
            {
                _mediaPlayer.SetSpu(frSub.Id);
            }
            else
            {
                var anyFr = spuTracks.FirstOrDefault(t => IsFrenchTrack(t.Name));
                if (anyFr.Id > 0)
                {
                    _mediaPlayer.SetSpu(anyFr.Id);
                }
                else
                {
                    var extFr = _payload.Subtitles.FirstOrDefault(s => s.IsFrench && StreamSecurityShield.IsSafeStreamUrl(s.Url, true))
                                ?? _payload.Subtitles.FirstOrDefault(s => StreamSecurityShield.IsSafeStreamUrl(s.Url, true));
                    if (extFr != null)
                    {
                        try { _mediaPlayer.AddSlave(MediaSlaveType.Subtitle, extFr.Url, true); } catch { }
                    }
                }
            }
        }
        UpdateSublineSummary();
    }

    private void UpdateSublineSummary()
    {
        if (_payload == null || _mediaPlayer == null) return;
        var st = _payload.Streams.ElementAtOrDefault(_currentStreamIdx);
        var curAud = (_mediaPlayer.AudioTrackDescription ?? Array.Empty<TrackDescription>())
            .FirstOrDefault(t => t.Id == _mediaPlayer.AudioTrack).Name;
        var parts = new List<string> { $"Source #{_currentStreamIdx + 1}/{_payload.Streams.Count}" };
        if (!string.IsNullOrWhiteSpace(curAud)) parts.Add(curAud);
        if (!string.IsNullOrWhiteSpace(st?.Name)) parts.Add(st.Name);
        TxtSubline.Text = string.Join(" • ", parts);
    }

    private static bool IsFrenchTrack(string? name)
    {
        var s = (name ?? "").ToLowerInvariant();
        return s.Contains("français") || s.Contains("francais") || s.Contains("french") ||
               s.Contains("[fr]") || s.Contains("(fr)") || s.Contains("vf") || s.Contains("fre") || s.Contains("fra");
    }

    private static bool IsAudioDescTrack(string? name)
    {
        var s = (name ?? "").ToLowerInvariant();
        return s.Contains("audiodesc") || s.Contains("audio desc") || s.Contains("visually") ||
               s.Contains("malvoyant") || s.Contains("[ad]") || s.Contains("(ad)") || s.Contains(" v.i.");
    }

    private static bool IsForcedTrack(string? name)
    {
        var s = (name ?? "").ToLowerInvariant();
        return s.Contains("forced") || s.Contains("forcé") || s.Contains("force");
    }

    private static bool MatchesOrigLang(string? name, string origIso)
    {
        var s = (name ?? "").ToLowerInvariant();
        return origIso switch
        {
            "ja" or "jpn" => s.Contains("japan") || s.Contains("japon") || s.Contains("jpn") || s.Contains("[ja]"),
            "ko" or "kor" => s.Contains("korean") || s.Contains("coréen") || s.Contains("coreen") || s.Contains("kor") || s.Contains("[ko]"),
            "en" or "eng" => s.Contains("english") || s.Contains("anglais") || s.Contains("eng") || s.Contains("[en]"),
            "es" or "spa" => s.Contains("spanish") || s.Contains("espagnol") || s.Contains("spa"),
            "de" or "deu" => s.Contains("german") || s.Contains("allemand") || s.Contains("ger") || s.Contains("deu"),
            "it" or "ita" => s.Contains("italian") || s.Contains("italien") || s.Contains("ita"),
            _ => s.Contains(origIso)
        };
    }

    private void UiTimer_Tick(object? sender, EventArgs e)
    {
        if (_mediaPlayer == null || _payload == null || _isClosing) return;
        var curSec = Math.Max(0, _mediaPlayer.Time / 1000.0);
        var durSec = Math.Max(0, _mediaPlayer.Length / 1000.0);
        if (!_isDraggingSeek && durSec > 1 && !_payload.IsLiveTv)
        {
            SeekSlider.Maximum = durSec;
            SeekSlider.Value = Math.Min(curSec, durSec);
            TxtCurTime.Text = FormatTime(curSec);
            TxtTotalTime.Text = FormatTime(durSec);
        }
        if (!_payload.IsLiveTv && _voiceEngine.HasCues && (_voiceEngine.VoiceEnabled || _activeLangMode == "vostfr"))
        {
            var line = _voiceEngine.EvaluateAt(curSec, _mediaPlayer.IsPlaying);
            if (!string.IsNullOrWhiteSpace(line) && _voiceEngine.VoiceEnabled)
            {
                SubtitleOverlayText.Text = line;
                SubtitleOverlayBorder.Visibility = Visibility.Visible;
            }
            else
            {
                SubtitleOverlayBorder.Visibility = Visibility.Collapsed;
            }
        }
        else if (SubtitleOverlayBorder.Visibility == Visibility.Visible)
        {
            SubtitleOverlayBorder.Visibility = Visibility.Collapsed;
        }
        if ((DateTime.UtcNow - _lastProgressPushAt).TotalSeconds >= 5 && curSec >= 2 && !_payload.IsLiveTv)
        {
            EmitProgressNow(force: false);
        }
    }

    private void EmitProgressNow(bool force)
    {
        if (_mediaPlayer == null || _payload == null || _payload.IsLiveTv) return;
        var curSec = Math.Max(0, _mediaPlayer.Time / 1000.0);
        var durSec = Math.Max(0, _mediaPlayer.Length / 1000.0);
        if (curSec < 2 && !force) return;
        _lastProgressPushAt = DateTime.UtcNow;
        BridgeEvent?.Invoke("progress", new { position = curSec, duration = durSec, finalSave = force });
    }

    public void StopPlayback(bool notifyWeb = false)
    {
        if (_isClosing) return;
        _isClosing = true;
        _uiTimer.Stop();
        _hudHideTimer.Stop();
        _failoverTimer.Stop();
        StopSpeedBoost();
        SeekPreviewCard.Visibility = Visibility.Collapsed;
        _voiceEngine.Clear();
        SubtitleOverlayBorder.Visibility = Visibility.Collapsed;
        if (notifyWeb) EmitProgressNow(force: true);
        try { _mediaPlayer?.Stop(); } catch { }
        try { _currentMedia?.Dispose(); _currentMedia = null; } catch { }
        OverlayRoot.Cursor = Cursors.Arrow;
        if (notifyWeb) BridgeEvent?.Invoke("closed", new { });
    }

    private void ClosePlayerInternal()
    {
        StopPlayback(notifyWeb: true);
        RequestClose?.Invoke();
    }

    public void HandleShortcutKey(KeyEventArgs e)
    {
        if (_mediaPlayer == null) return;
        switch (e.Key)
        {
            case Key.Space:
            case Key.Enter:
                e.Handled = true;
                if (e.IsRepeat)
                {
                    if (_payload?.IsLiveTv != true && _holdSpeedRate > 1.05f) StartSpeedBoost();
                }
                else if (!_isSpeedBoosting && e.Key == Key.Space)
                {
                    TogglePlayPause();
                }
                break;
            case Key.Left:
                e.Handled = true;
                SeekRelative(-10);
                break;
            case Key.Right:
                e.Handled = true;
                SeekRelative(10);
                break;
            case Key.Up:
                e.Handled = true;
                AdjustVolume(5);
                break;
            case Key.Down:
                e.Handled = true;
                AdjustVolume(-5);
                break;
            case Key.F:
            case Key.F11:
                e.Handled = true;
                RequestToggleFullscreen?.Invoke();
                break;
            case Key.M:
                e.Handled = true;
                ToggleMute();
                break;
            case Key.V:
                e.Handled = true;
                ToggleVoiceSubtitles();
                break;
            case Key.Escape:
                e.Handled = true;
                if (AvDrawer.Visibility == Visibility.Visible || SourcesDrawer.Visibility == Visibility.Visible)
                {
                    AvDrawer.Visibility = Visibility.Collapsed;
                    SourcesDrawer.Visibility = Visibility.Collapsed;
                    ResetHudHideTimer();
                }
                else
                {
                    ClosePlayerInternal();
                }
                break;
        }
    }

    public void HandleShortcutKeyUp(KeyEventArgs e)
    {
        if (e.Key == Key.Space || e.Key == Key.Enter)
        {
            if (_isSpeedBoosting)
            {
                e.Handled = true;
                StopSpeedBoost();
            }
        }
    }

    private void TogglePlayPause()
    {
        if (_mediaPlayer == null) return;
        if (_mediaPlayer.IsPlaying)
        {
            _mediaPlayer.Pause();
            _voiceEngine.StopSpeaking();
            ShowToast("⏸ Pause");
        }
        else
        {
            _mediaPlayer.Play();
            ShowToast("▶ Lecture");
        }
        ShowHud(autoHide: true);
    }

    private void SeekRelative(double deltaSec)
    {
        if (_mediaPlayer == null || _payload?.IsLiveTv == true) return;
        var nextMs = Math.Max(0, _mediaPlayer.Time + (long)(deltaSec * 1000));
        if (_mediaPlayer.Length > 0) nextMs = Math.Min(nextMs, _mediaPlayer.Length - 500);
        _mediaPlayer.Time = nextMs;
        _voiceEngine.StopSpeaking();
        _voiceEngine.ResetSpokenTracking();
        ShowToast(deltaSec > 0 ? $"+{(int)deltaSec}s" : $"{(int)deltaSec}s");
        ShowHud(autoHide: true);
    }

    private void AdjustVolume(int delta)
    {
        if (_mediaPlayer == null) return;
        _isMuted = false;
        _lastVolume = Math.Clamp(_lastVolume + delta, 0, 100);
        _mediaPlayer.Mute = false;
        _mediaPlayer.Volume = _lastVolume;
        VolumeSlider.Value = _lastVolume;
        BtnMute.Content = _lastVolume == 0 ? "🔇" : "🔊";
        ShowToast($"🔊 Volume {_lastVolume} %");
        ShowHud(autoHide: true);
    }

    private void ToggleMute()
    {
        if (_mediaPlayer == null) return;
        _isMuted = !_isMuted;
        _mediaPlayer.Mute = _isMuted;
        BtnMute.Content = _isMuted ? "🔇" : "🔊";
        ShowToast(_isMuted ? "🔇 Son coupé" : $"🔊 Volume {_lastVolume} %");
        ShowHud(autoHide: true);
    }

    private void UpdateLangButtonLabel()
    {
        BtnLangToggle.Content = _activeLangMode == "vostfr" ? "VOSTFR" : "VF";
    }

    private void UpdateVoiceButtonLabel()
    {
        BtnVoiceToggle.Content = _voiceEngine.VoiceEnabled ? "🔊 Voix ON" : "🔇 Voix ST";
        BtnVoiceToggle.Background = new SolidColorBrush(_voiceEngine.VoiceEnabled
            ? Color.FromRgb(229, 9, 20)
            : Color.FromArgb(170, 26, 26, 36));
    }

    private void ToggleVoiceSubtitles()
    {
        if (_payload?.IsLiveTv == true) return;
        _voiceEngine.VoiceEnabled = !_voiceEngine.VoiceEnabled;
        if (!_voiceEngine.VoiceEnabled)
        {
            _voiceEngine.StopSpeaking();
            SubtitleOverlayBorder.Visibility = Visibility.Collapsed;
        }
        else
        {
            _voiceEngine.ResetSpokenTracking();
            if (!_voiceEngine.HasCues)
            {
                _ = LoadVoiceSubtitlesForCurrentStreamAsync();
            }
        }
        UpdateVoiceButtonLabel();
        BridgeEvent?.Invoke("voiceToggle", new { enabled = _voiceEngine.VoiceEnabled });
        ShowToast(_voiceEngine.VoiceEnabled ? "🔊 Lecture vocale HD activée" : "🔇 Lecture vocale désactivée");
        ShowHud(autoHide: true);
    }

    private async System.Threading.Tasks.Task LoadVoiceSubtitlesForCurrentStreamAsync()
    {
        if (_payload == null || _payload.IsLiveTv) return;
        var ext = _payload.Subtitles.FirstOrDefault(s => s.IsFrench && StreamSecurityShield.IsSafeStreamUrl(s.Url, true))
                  ?? _payload.Subtitles.FirstOrDefault(s => StreamSecurityShield.IsSafeStreamUrl(s.Url, true));
        if (ext != null && !string.Equals(_activeExternalSubUrl, ext.Url, StringComparison.OrdinalIgnoreCase))
        {
            _activeExternalSubUrl = ext.Url;
            var count = await _voiceEngine.LoadFromUrlAsync(ext.Url);
            if (count > 0) return;
        }

        // Si aucun sous-titre externe n'existe, extraire la piste FR intégrée du MKV via /sub/extract (0 % vidéo)
        var curStream = _payload.Streams.ElementAtOrDefault(_currentStreamIdx);
        if (curStream == null || string.IsNullOrWhiteSpace(curStream.Url) || string.IsNullOrWhiteSpace(_voiceEngine.GatewayBaseUrl)) return;
        try
        {
            using var client = new System.Net.Http.HttpClient { Timeout = TimeSpan.FromSeconds(12) };
            var gw = _voiceEngine.GatewayBaseUrl.TrimEnd('/');
            var resp = await client.GetStringAsync($"{gw}/sub/extract?url={Uri.EscapeDataString(curStream.Url)}");
            using var doc = System.Text.Json.JsonDocument.Parse(resp);
            if (doc.RootElement.TryGetProperty("subtitleTracks", out var arr) && arr.ValueKind == System.Text.Json.JsonValueKind.Array)
            {
                string? pickedRel = null;
                foreach (var item in arr.EnumerateArray())
                {
                    var rel = item.TryGetProperty("url", out var uProp) ? uProp.GetString() : null;
                    var isFr = item.TryGetProperty("isFrench", out var fProp) && fProp.GetBoolean();
                    var isForced = item.TryGetProperty("isForced", out var foProp) && foProp.GetBoolean();
                    if (string.IsNullOrWhiteSpace(rel)) continue;
                    if (isFr && !isForced) { pickedRel = rel; break; }
                    pickedRel ??= rel;
                }
                if (!string.IsNullOrWhiteSpace(pickedRel))
                {
                    var fullVtt = pickedRel.StartsWith("http", StringComparison.OrdinalIgnoreCase) ? pickedRel : $"{gw}{pickedRel}";
                    _activeExternalSubUrl = fullVtt;
                    await _voiceEngine.LoadFromUrlAsync(fullVtt);
                }
            }
        }
        catch { }
    }

    private void ShowHud(bool autoHide)
    {
        HudLayer.Visibility = Visibility.Visible;
        OverlayRoot.Cursor = Cursors.Arrow;
        if (autoHide) ResetHudHideTimer();
        else _hudHideTimer.Stop();
    }

    private void ResetHudHideTimer()
    {
        _hudHideTimer.Stop();
        _hudHideTimer.Start();
    }

    private void ShowToast(string text)
    {
        ToastText.Text = text;
        ToastBadge.Visibility = Visibility.Visible;
        _toastTimer.Stop();
        _toastTimer.Start();
    }

    private void RebuildAvDrawer()
    {
        AudioTracksPanel.Children.Clear();
        SubtitleTracksPanel.Children.Clear();
        if (_mediaPlayer == null) return;

        var audioTracks = (_mediaPlayer.AudioTrackDescription ?? Array.Empty<TrackDescription>()).Where(t => t.Id >= 0).ToList();
        foreach (var tr in audioTracks)
        {
            var active = tr.Id == _mediaPlayer.AudioTrack;
            var btn = CreateDrawerOptionButton(tr.Name ?? $"Piste #{tr.Id}", active, () =>
            {
                _mediaPlayer.SetAudioTrack(tr.Id);
                UpdateSublineSummary();
                RebuildAvDrawer();
                ShowToast($"Audio : {tr.Name}");
            });
            AudioTracksPanel.Children.Add(btn);
        }

        // Sous-titres : Désactivés + pistes intégrées + pistes externes
        SubtitleTracksPanel.Children.Add(CreateDrawerOptionButton("Désactivés", _mediaPlayer.Spu < 0, () =>
        {
            _mediaPlayer.SetSpu(-1);
            RebuildAvDrawer();
            ShowToast("Sous-titres désactivés");
        }));

        var spuTracks = (_mediaPlayer.SpuDescription ?? Array.Empty<TrackDescription>()).Where(t => t.Id >= 0).ToList();
        foreach (var sp in spuTracks)
        {
            var active = sp.Id == _mediaPlayer.Spu;
            SubtitleTracksPanel.Children.Add(CreateDrawerOptionButton(sp.Name ?? $"ST #{sp.Id}", active, () =>
            {
                _mediaPlayer.SetSpu(sp.Id);
                RebuildAvDrawer();
                ShowToast($"Sous-titres : {sp.Name}");
            }));
        }

        if (_payload?.Subtitles?.Count > 0)
        {
            foreach (var ext in _payload.Subtitles.Take(6))
            {
                if (!StreamSecurityShield.IsSafeStreamUrl(ext.Url, true)) continue;
                var lbl = string.IsNullOrWhiteSpace(ext.Label) ? (ext.IsFrench ? "Français (externe)" : ext.Lang) : ext.Label;
                SubtitleTracksPanel.Children.Add(CreateDrawerOptionButton($"🌐 {lbl}", false, () =>
                {
                    try { _mediaPlayer.AddSlave(MediaSlaveType.Subtitle, ext.Url, true); } catch { }
                    ShowToast($"Sous-titres chargés : {lbl}");
                    AvDrawer.Visibility = Visibility.Collapsed;
                }));
            }
        }
    }

    private void RebuildSourcesDrawer()
    {
        SourcesListPanel.Children.Clear();
        if (_payload == null) return;
        for (var i = 0; i < _payload.Streams.Count; i++)
        {
            var idx = i;
            var st = _payload.Streams[i];
            var isLastUsed = !string.IsNullOrWhiteSpace(_payload.LastUsedStreamUrl)
                && string.Equals(st.Url, _payload.LastUsedStreamUrl, StringComparison.OrdinalIgnoreCase);
            var title = $"#{i + 1} — {st.Name}" + (isLastUsed ? "  ✓ Dernière utilisée" : "");
            if (!string.IsNullOrWhiteSpace(st.Description))
            {
                var firstLine = st.Description.Replace("\r", "").Split('\n').FirstOrDefault()?.Trim() ?? "";
                if (firstLine.Length > 58) firstLine = firstLine[..58] + "…";
                if (!string.IsNullOrEmpty(firstLine)) title += $"\n{firstLine}";
            }
            SourcesListPanel.Children.Add(CreateDrawerOptionButton(title, i == _currentStreamIdx, () =>
            {
                SourcesDrawer.Visibility = Visibility.Collapsed;
                _pendingStartSeconds = Math.Max(0, (_mediaPlayer?.Time ?? 0) / 1000.0);
                PlayStreamIndex(idx);
            }));
        }
    }

    private Button CreateDrawerOptionButton(string text, bool isSelected, Action onClick)
    {
        var btn = new Button
        {
            Content = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap },
            HorizontalContentAlignment = HorizontalAlignment.Left,
            Margin = new Thickness(0, 0, 0, 6),
            Padding = new Thickness(12, 8, 12, 8),
            Foreground = Brushes.White,
            Background = new SolidColorBrush(isSelected ? Color.FromRgb(229, 9, 20) : Color.FromArgb(40, 255, 255, 255)),
            BorderBrush = new SolidColorBrush(isSelected ? Colors.White : Color.FromArgb(55, 255, 255, 255)),
            BorderThickness = new Thickness(1),
            Cursor = Cursors.Hand
        };
        btn.Click += (_, _) => onClick();
        return btn;
    }

    private static string FormatTime(double sec)
    {
        var ts = TimeSpan.FromSeconds(Math.Max(0, sec));
        return ts.TotalHours >= 1
            ? $"{(int)ts.TotalHours}:{ts.Minutes:D2}:{ts.Seconds:D2}"
            : $"{ts.Minutes}:{ts.Seconds:D2}";
    }

    private void OverlayRoot_MouseMove(object sender, MouseEventArgs e)
    {
        ShowHud(autoHide: true);
    }

    private void OverlayRoot_MouseLeftButtonDown(object sender, MouseButtonEventArgs e)
    {
        if (e.OriginalSource is DependencyObject dep && FindParent<Button>(dep) != null) return;
        if (e.OriginalSource is DependencyObject depS && FindParent<Slider>(depS) != null) return;
        if (AvDrawer.Visibility == Visibility.Visible || SourcesDrawer.Visibility == Visibility.Visible)
        {
            AvDrawer.Visibility = Visibility.Collapsed;
            SourcesDrawer.Visibility = Visibility.Collapsed;
            ResetHudHideTimer();
            return;
        }
        _mouseHoldTriggeredBoost = false;
        if (_payload?.IsLiveTv != true && _holdSpeedRate > 1.05f && _mediaPlayer?.IsPlaying == true)
        {
            _holdSpeedTimer.Stop();
            _holdSpeedTimer.Start();
        }
    }

    private void OverlayRoot_MouseLeftButtonUp(object sender, MouseButtonEventArgs e)
    {
        _holdSpeedTimer.Stop();
        if (_mouseHoldTriggeredBoost || _isSpeedBoosting)
        {
            _mouseHoldTriggeredBoost = false;
            StopSpeedBoost();
            return;
        }
        if (e.OriginalSource is DependencyObject dep && FindParent<Button>(dep) != null) return;
        if (e.OriginalSource is DependencyObject depS && FindParent<Slider>(depS) != null) return;
        var now = DateTime.UtcNow;
        if ((now - _lastClickAt).TotalMilliseconds < 320)
        {
            _lastClickAt = DateTime.MinValue;
            RequestToggleFullscreen?.Invoke();
            return;
        }
        _lastClickAt = now;
        TogglePlayPause();
    }

    private static T? FindParent<T>(DependencyObject child) where T : DependencyObject
    {
        var p = VisualTreeHelper.GetParent(child);
        while (p != null)
        {
            if (p is T match) return match;
            p = VisualTreeHelper.GetParent(p);
        }
        return null;
    }

    private void BtnBack_Click(object sender, RoutedEventArgs e) => ClosePlayerInternal();
    private void BtnFullscreen_Click(object sender, RoutedEventArgs e) => RequestToggleFullscreen?.Invoke();
    private void BtnPlayPause_Click(object sender, RoutedEventArgs e) => TogglePlayPause();
    private void BtnSeekBack_Click(object sender, RoutedEventArgs e) => SeekRelative(-10);
    private void BtnSeekFwd_Click(object sender, RoutedEventArgs e) => SeekRelative(10);
    private void BtnMute_Click(object sender, RoutedEventArgs e) => ToggleMute();
    private void BtnVoiceToggle_Click(object sender, RoutedEventArgs e) => ToggleVoiceSubtitles();

    private void BtnLangToggle_Click(object sender, RoutedEventArgs e)
    {
        _activeLangMode = _activeLangMode == "vf" ? "vostfr" : "vf";
        _wantAudioDesc = false;
        UpdateLangButtonLabel();
        ApplyPreferredAudioAndSubtitleTracks();
        if (_activeLangMode == "vostfr" && !_voiceEngine.HasCues)
        {
            _ = LoadVoiceSubtitlesForCurrentStreamAsync();
        }
        BridgeEvent?.Invoke("langChanged", new { langMode = _activeLangMode });
        ShowToast(_activeLangMode == "vostfr" ? "Mode VOSTFR activé" : "Mode VF activé");
    }

    private void BtnNextEpisode_Click(object sender, RoutedEventArgs e)
    {
        EmitProgressNow(force: true);
        BridgeEvent?.Invoke("nextEpisode", new { });
    }

    private void BtnAvDrawer_Click(object sender, RoutedEventArgs e)
    {
        SourcesDrawer.Visibility = Visibility.Collapsed;
        if (AvDrawer.Visibility == Visibility.Visible)
        {
            AvDrawer.Visibility = Visibility.Collapsed;
            ResetHudHideTimer();
        }
        else
        {
            RebuildAvDrawer();
            AvDrawer.Visibility = Visibility.Visible;
            ShowHud(autoHide: false);
        }
    }

    private void BtnSourcesDrawer_Click(object sender, RoutedEventArgs e)
    {
        AvDrawer.Visibility = Visibility.Collapsed;
        if (SourcesDrawer.Visibility == Visibility.Visible)
        {
            SourcesDrawer.Visibility = Visibility.Collapsed;
            ResetHudHideTimer();
        }
        else
        {
            RebuildSourcesDrawer();
            SourcesDrawer.Visibility = Visibility.Visible;
            ShowHud(autoHide: false);
        }
    }

    private void BtnCloseDrawers_Click(object sender, RoutedEventArgs e)
    {
        AvDrawer.Visibility = Visibility.Collapsed;
        SourcesDrawer.Visibility = Visibility.Collapsed;
        ResetHudHideTimer();
    }

    private void UpdateSeekPreviewAtRatio(double ratio)
    {
        if (!_seekPreviewEnabled || _payload?.IsLiveTv == true || SeekSlider.Maximum <= 1)
        {
            SeekPreviewCard.Visibility = Visibility.Collapsed;
            return;
        }
        var clamped = Math.Clamp(ratio, 0.0, 1.0);
        var sec = clamped * SeekSlider.Maximum;
        SeekPreviewTime.Text = FormatTime(sec);
        var trackWidth = SeekPreviewCanvas.ActualWidth > 10 ? SeekPreviewCanvas.ActualWidth : ActualWidth - 40;
        var left = Math.Clamp(clamped * trackWidth - 94, 0, Math.Max(0, trackWidth - 188));
        Canvas.SetLeft(SeekPreviewCard, left);
        SeekPreviewCard.Visibility = Visibility.Visible;
    }

    private void SeekSlider_MouseMove(object sender, MouseEventArgs e)
    {
        if (!_seekPreviewEnabled || SeekSlider.ActualWidth <= 10 || SeekSlider.Maximum <= 1) return;
        var pos = e.GetPosition(SeekSlider);
        UpdateSeekPreviewAtRatio(pos.X / SeekSlider.ActualWidth);
    }

    private void SeekSlider_MouseLeave(object sender, MouseEventArgs e)
    {
        if (!_isDraggingSeek) SeekPreviewCard.Visibility = Visibility.Collapsed;
    }

    private void SeekSlider_DragStart(object sender, MouseButtonEventArgs e)
    {
        _isDraggingSeek = true;
        _hudHideTimer.Stop();
        if (SeekSlider.ActualWidth > 10)
        {
            UpdateSeekPreviewAtRatio(e.GetPosition(SeekSlider).X / SeekSlider.ActualWidth);
        }
    }

    private void SeekSlider_DragEnd(object sender, MouseButtonEventArgs e)
    {
        _isDraggingSeek = false;
        SeekPreviewCard.Visibility = Visibility.Collapsed;
        if (_mediaPlayer != null && _payload?.IsLiveTv != true)
        {
            _mediaPlayer.Time = (long)(SeekSlider.Value * 1000);
            _voiceEngine.StopSpeaking();
            _voiceEngine.ResetSpokenTracking();
        }
        ResetHudHideTimer();
    }

    private void SeekSlider_ValueChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (_isDraggingSeek)
        {
            TxtCurTime.Text = FormatTime(SeekSlider.Value);
            if (SeekSlider.Maximum > 1) UpdateSeekPreviewAtRatio(SeekSlider.Value / SeekSlider.Maximum);
        }
    }

    private void VolumeSlider_ValueChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (_mediaPlayer == null) return;
        _lastVolume = (int)Math.Round(VolumeSlider.Value);
        _isMuted = _lastVolume == 0;
        _mediaPlayer.Mute = _isMuted;
        _mediaPlayer.Volume = _lastVolume;
        BtnMute.Content = _isMuted ? "🔇" : "🔊";
    }

    public void Dispose()
    {
        StopPlayback(notifyWeb: false);
        _voiceEngine.Dispose();
        try { _mediaPlayer?.Dispose(); } catch { }
        try { _libVlc?.Dispose(); } catch { }
    }
}
