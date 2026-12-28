using System.Collections.Generic;
using System.Text.Json.Serialization;

namespace PinceflixWindows.Models;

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
}

public sealed class NativePlayPayload
{
    [JsonPropertyName("title")]
    public string Title { get; set; } = "Pinceflix";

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
