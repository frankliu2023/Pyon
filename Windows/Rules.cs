// SPDX-License-Identifier: GPL-3.0-only
using System;
using System.Linq;

namespace Pyon;

internal sealed class Rules
{
    private long last = -100000;
    private int attempts;

    internal static bool Video(string? address)
    {
        if (!Uri.TryCreate(address, UriKind.Absolute, out var uri) || uri.Scheme != "https" ||
            uri.UserInfo.Length > 0 || !uri.IsDefaultPort ||
            uri.Host is not ("www.youtube.com" or "youtube.com" or "m.youtube.com")) return false;
        if (uri.AbsolutePath == "/watch")
            return uri.Query.TrimStart('?').Split('&').Any(v => v.StartsWith("v=", StringComparison.Ordinal) && v.Length > 2);
        return new[] { "/shorts/", "/live/", "/embed/" }.Any(path =>
            uri.AbsolutePath.StartsWith(path, StringComparison.Ordinal) && uri.AbsolutePath.Length > path.Length);
    }

    internal static bool Player(string name, string id) =>
        id == "movie_player" || name.Trim().ToLowerInvariant() is "youtube video player" or "youtube 视频播放器" or "youtube 影片播放器";

    internal static bool Skip(string name) => name.Trim().ToLowerInvariant() is
        "skip" or "skip ad" or "skip ads" or "skip advertisement" or "跳过" or "跳过广告" or
        "略過" or "略過廣告" or "跳過" or "跳過廣告" or "スキップ" or "広告をスキップ" or "광고 건너뛰기";

    internal bool Ready(long now)
    {
        if (now - last >= 15000) attempts = 0;
        return attempts < 3 && now - last >= 3000;
    }
    internal void Attempt(long now) { last = now; attempts++; }
    internal void Gone() { attempts = 0; }
}

internal enum Sound { Unknown, Audible, Muted }

internal sealed class AdAudio
{
    private static readonly System.Text.RegularExpressions.Regex AdLabel = new(
        @"^(?:(?:ad|ads|sponsored|广告|廣告)\s*(?:[·•:：-]\s*)?(?:\d{1,2}:\d{2}|\d{1,2}\s+(?:of|/)\s+\d{1,2}|\d{1,2}秒)|skip (?:ads? )?in \d{1,2}(?: seconds?)?|(?:还有|還有)?\d{1,2}\s*秒后可跳过广告|\d{1,2}\s*秒後可略過廣告)$",
        System.Text.RegularExpressions.RegexOptions.CultureInvariant);

    internal static bool AdShowing(string classes) =>
        classes.Split(' ', StringSplitOptions.RemoveEmptyEntries).Contains("ad-showing");

    internal static bool AdMarker(string label)
    {
        if (label.Length > 100) return false;
        var text = label.Trim().ToLowerInvariant();
        return text is "ad" or "ads" or "广告" or "廣告" or "ad choices" or "why this ad?" or
        "skip ad" or "skip ads" or "skip advertisement" or "跳过广告" or "跳過廣告" or
        "略過廣告" or "広告をスキップ" or "광고 건너뛰기" or
        "my ad center" or "about this ad" or "sponsored" or "我的广告中心" or "我的廣告中心" or
        "关于此广告" or "關於這則廣告" or "赞助商广告" or "贊助商廣告" or "広告について" or "スポンサー"
            || AdLabel.IsMatch(text);
    }

    // Chrome can hide the control strip during uninterrupted playback.
    // Only accept a hidden action with a player-specific shortcut or class.
    internal static bool VolumeTarget(string label, bool visible, string classes) =>
        State(label) != Sound.Unknown && (visible ||
            label.Trim().EndsWith("(m)", StringComparison.OrdinalIgnoreCase) ||
            classes.Split(' ').Contains("ytp-mute-button"));

    // The button label describes the available action, not the current state.
    internal static Sound State(string label) => label.Trim().ToLowerInvariant() switch {
        "mute (m)" or "mute" or "静音" or "静音 (m)" or "靜音" or "靜音 (m)" or "ミュート (m)" => Sound.Audible,
        "unmute (m)" or "unmute" or "取消静音" or "取消静音 (m)" or "取消靜音" or "取消靜音 (m)" or "ミュートを解除 (m)" => Sound.Muted,
        _ => Sound.Unknown
    };

    internal bool OwnsMute { get; private set; }
    private bool handsOff;
    private long restoreUntil, retryAt;

    internal void Reset()
    {
        OwnsMute = handsOff = false;
        restoreUntil = retryAt = 0;
    }

    internal void Observe(bool ad, Sound state, long now, Func<Sound,bool> press)
    {
        if (ad) {
            restoreUntil = 0;
            if (state == Sound.Unknown || handsOff) return;
            if (state == Sound.Muted) {
                if (!OwnsMute) handsOff = true;
                return;
            }
            if (OwnsMute) {
                // A user unmuted during this ad, or the initial press had no effect.
                OwnsMute = false;
                handsOff = true;
                return;
            }
            if (press(Sound.Audible)) OwnsMute = true;
            return;
        }
        handsOff = false;
        if (!OwnsMute || state == Sound.Audible) { Reset(); return; }
        if (restoreUntil == 0) restoreUntil = now + 8000;
        if (now >= restoreUntil) { Reset(); return; }
        // Invoke may succeed before the UI updates. Recheck on the next scan.
        if (state == Sound.Muted && now >= retryAt && press(Sound.Muted)) retryAt = now + 1400;
    }

    internal bool CanRestore(long now) =>
        OwnsMute && now >= retryAt && (restoreUntil == 0 || now < restoreUntil);
}

// In-memory evidence belongs to one foreground document. Never persist the URL.
internal sealed class Savings
{
    private int? pending;
    private long pressedAt;
    internal bool Pending => pending.HasValue;
    internal void Reset() => pending = null;
    internal void Click(int? remaining, long now)
    {
        pending = remaining is > 0 and <= 600 ? remaining : 0;
        pressedAt = now;
    }

    internal int? Confirm(bool ad, bool playback, long now)
    {
        if (now - pressedAt > 6000) Reset();
        if (ad || !playback || !Pending) return null;
        var result = pending;
        Reset();
        return result;
    }

    internal static string Format(long seconds) => seconds switch {
        <= 0 => "—",
        < 60 => $"{seconds}s",
        < 3600 => $"{seconds/60}m {seconds%60}s",
        _ => $"{seconds/3600}h {seconds/60%60}m {seconds%60}s"
    };

    // Accept only a complete time label. A skip countdown is not an ad duration.
    private static readonly System.Text.RegularExpressions.Regex Clock = new(
        @"^(?:(?<m>[0-9]{1,3})[:：](?<s>[0-5][0-9])|(?:(?<m>[0-9]{1,3})\s*(?:minutes?|mins?|分(?:钟|鐘)?)\s*,?\s*)?(?<s>[0-9]{1,2})\s*(?:seconds?|secs?|秒))$",
        System.Text.RegularExpressions.RegexOptions.IgnoreCase | System.Text.RegularExpressions.RegexOptions.CultureInvariant);
    private static int? Seconds(string text)
    {
        var m = Clock.Match(text.Trim());
        if (!m.Success) return null;
        int seconds = int.Parse(m.Groups["s"].Value);
        if (seconds > 59) return null;
        return seconds + (m.Groups["m"].Success ? int.Parse(m.Groups["m"].Value) * 60 : 0);
    }
    internal static bool PlaybackTimer(string text) =>
        text.Length <= 100 && (text.Contains(" / ") || text.Contains(" of ", StringComparison.OrdinalIgnoreCase)
            || text.Contains('／')) && text.Any(char.IsAsciiDigit);

    internal static int? Remaining(string text)
    {
        if (text.Length > 100) return null;
        var pair = text.ToLowerInvariant().Split(new[] { "/", " of ", "／" }, StringSplitOptions.None);
        if (pair.Length != 2 || Seconds(pair[0]) is not int elapsed || Seconds(pair[1]) is not int total ||
            total <= elapsed || total > 600) return null;
        return total - elapsed;
    }
}
