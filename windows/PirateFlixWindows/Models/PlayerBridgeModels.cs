using System.Collections.Generic;
using System.Text.Json.Serialization;

namespace PirateFlixWindows.Models;

public sealed class BridgeMessageEnvelope
{
    [JsonPropertyName("type")]
    public string Type { get; set; } = "";

    [JsonPropertyName("payload")]
    public NativePlayPayload? Payload { get; set; }

    [JsonPropertyName("url")]
    public string? Url { get; set; }

    [JsonPropertyName("version")]
    public string? Version { get; set; }

    [JsonPropertyName("theme")]
    public string? Theme { get; set; }
}

public sealed class NativePlayPayload
{
    [JsonPropertyName("title")]
    public string Title { get; set; } = "PirateFlix";

    [JsonPropertyName("startIndex")]
    public int StartIndex { get; set; }

    [JsonPropertyName("startSeconds")]
    public double StartSeconds { get; set; }

    [JsonPropertyName("langMode")]
    public string LangMode { get; set; } = "vf";

    [JsonPropertyName("wantAudioDesc")]
    public bool WantAudioDesc { get; set; }

    [JsonPropertyName("origLang")]
    public string OrigLang { get; set; } = "";

    [JsonPropertyName("isLiveTv")]
    public bool IsLiveTv { get; set; }

    [JsonPropertyName("nextEpisodeTitle")]
    public string? NextEpisodeTitle { get; set; }

    [JsonPropertyName("voiceStActive")]
    public bool VoiceStActive { get; set; }

    [JsonPropertyName("ttsVoice")]
    public string TtsVoice { get; set; } = "fr-FR-HenriNeural";

    [JsonPropertyName("ttsVolume")]
    public double TtsVolume { get; set; } = 0.72;

    [JsonPropertyName("ttsRate")]
    public double TtsRate { get; set; } = 1.05;

    [JsonPropertyName("gatewayUrl")]
    public string GatewayUrl { get; set; } = "https://pinceflix-hls-v3.onrender.com";

    [JsonPropertyName("subFontScale")]
    public double SubFontScale { get; set; } = 1.0;

    [JsonPropertyName("subBgOpacity")]
    public double SubBgOpacity { get; set; } = 0.0;

    [JsonPropertyName("subTextOpacity")]
    public double SubTextOpacity { get; set; } = 1.0;

    [JsonPropertyName("holdSpeedRate")]
    public double HoldSpeedRate { get; set; } = 2.0;

    [JsonPropertyName("seekPreviewEnabled")]
    public bool SeekPreviewEnabled { get; set; } = true;

    [JsonPropertyName("backdropUrl")]
    public string BackdropUrl { get; set; } = "";

    [JsonPropertyName("lastUsedStreamUrl")]
    public string LastUsedStreamUrl { get; set; } = "";

    [JsonPropertyName("streams")]
    public List<BridgeStreamItem> Streams { get; set; } = new();

    [JsonPropertyName("subtitles")]
    public List<BridgeSubtitleItem> Subtitles { get; set; } = new();
}

public sealed class BridgeStreamItem
{
    [JsonPropertyName("url")]
    public string Url { get; set; } = "";

    [JsonPropertyName("name")]
    public string Name { get; set; } = "";

    [JsonPropertyName("description")]
    public string Description { get; set; } = "";
}

public sealed class BridgeSubtitleItem
{
    [JsonPropertyName("url")]
    public string Url { get; set; } = "";

    [JsonPropertyName("lang")]
    public string Lang { get; set; } = "";

    [JsonPropertyName("label")]
    public string Label { get; set; } = "";

    [JsonPropertyName("isFrench")]
    public bool IsFrench { get; set; }
}
