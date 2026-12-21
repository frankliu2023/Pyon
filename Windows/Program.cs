// SPDX-License-Identifier: GPL-3.0-only
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Automation;
using System.Windows.Forms;

namespace Pyon;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        using var single = new Mutex(true, @"Local\Pyon.Windows.Tray", out bool first);
        if (!first) return;
        ApplicationConfiguration.Initialize();
        using var tray = new Tray();
        Application.Run(tray);
    }
}

internal sealed class Tray : ApplicationContext
{
    private readonly NotifyIcon icon;
    private readonly System.Windows.Forms.Timer timer = new() { Interval = 1200 };
    private readonly ToolStripMenuItem status = new("Waiting for YouTube") { Enabled = false };
    private readonly ToolStripMenuItem count = new() { Enabled = false };
    private readonly ToolStripMenuItem resumed = new() { Enabled = false };
    private readonly ToolStripMenuItem saved = new() { Enabled = false };
    private long totalSeconds, totalResumed;
    private string StatsFile => Path.Combine(Path.GetDirectoryName(file)!, "stats.txt");
    private void ShowStats()
    {
        resumed.Text = $"Playback resumed: {totalResumed}";
        saved.Text = $"Est. saved: {Savings.Format(totalSeconds)}";
    }
    private readonly ToolStripMenuItem toggle = new("Auto-skip ads") { CheckOnClick = true, Checked = true };
    private readonly ToolStripMenuItem mute = new("Mute during ads") { CheckOnClick = true };
    private readonly ToolStripMenuItem startup = new("Launch at login");
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private static string Command => "\"" + Environment.ProcessPath + "\"";
    private readonly Scanner scanner = new();
    private readonly string file = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Pyon", "clicks.txt");
    private int clicks, generation;
    private bool busy, exiting;
    private string MuteFile => Path.Combine(Path.GetDirectoryName(file)!, "mute.txt");

    private void RefreshStartup()
    {
        try {
            using var key = Registry.CurrentUser.OpenSubKey(RunKey);
            startup.Checked = string.Equals(key?.GetValue("Pyon") as string, Command, StringComparison.OrdinalIgnoreCase);
        } catch (Exception) { startup.Enabled = false; }
    }

    private void ChangeStartup()
    {
        try {
            using var key = Registry.CurrentUser.CreateSubKey(RunKey);
            if (startup.Checked) {
                if (string.Equals(key.GetValue("Pyon") as string, Command, StringComparison.OrdinalIgnoreCase))
                    key.DeleteValue("Pyon", false);
            } else key.SetValue("Pyon", Command, RegistryValueKind.String);
        } catch (Exception) {
            MessageBox.Show("Could not update launch at login. Check Windows permissions.", "Pyon");
        }
        RefreshStartup();
    }

    internal Tray()
    {
        try { if (File.Exists(file)) int.TryParse(File.ReadAllText(file), out clicks); } catch (IOException) {} catch (UnauthorizedAccessException) {}
        count.Text = $"Skip clicks: {clicks}";
        try {
            if (File.Exists(StatsFile)) {
                var fields = File.ReadAllLines(StatsFile);
                if (fields.Length == 2 && long.TryParse(fields[0], out long n) && n >= 0 &&
                    long.TryParse(fields[1], out long seconds) && seconds >= 0) {
                    totalResumed = n;
                    totalSeconds = seconds;
                }
            }
        } catch (IOException) {} catch (UnauthorizedAccessException) {}
        ShowStats();
        try { mute.Checked = File.Exists(MuteFile) && File.ReadAllText(MuteFile) == "on"; }
        catch (Exception) { mute.Checked = false; }
        RefreshStartup();
        var menu = new ContextMenuStrip();
        menu.Items.Add("Pyon for Windows · 0.3.1 Alpha").Enabled = false;
        menu.Items.Add(status);
        menu.Items.Add(count);
        menu.Items.Add(resumed);
        menu.Items.Add(saved);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(toggle);
        menu.Items.Add(mute);
        menu.Items.Add(startup);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit Pyon", null, async (_, _) => {
            if (exiting) return;
            exiting = true;
            timer.Stop();
            Interlocked.Increment(ref generation);
            await Task.WhenAny(Task.Run(scanner.Stop), Task.Delay(3000));
            ExitThread();
        });
        startup.Click += (_, _) => ChangeStartup();
        mute.CheckedChanged += (_, _) => {
            Interlocked.Increment(ref generation);
            try {
                Directory.CreateDirectory(Path.GetDirectoryName(file)!);
                File.WriteAllText(MuteFile, mute.Checked ? "on" : "off");
            } catch (Exception) { MessageBox.Show("Could not save the mute preference.", "Pyon"); }
            if (!mute.Checked) _ = Task.Run(scanner.Stop);
        };
        icon = new NotifyIcon { Text = "Pyon", Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath) ?? SystemIcons.Application,
            ContextMenuStrip = menu, Visible = true };
        toggle.CheckedChanged += (_, _) => {
            Interlocked.Increment(ref generation);
            if (!toggle.Checked) _ = Task.Run(scanner.Stop);
            status.Text = toggle.Checked ? "Waiting for YouTube" : "Paused";
            icon.Text = toggle.Checked ? "Pyon" : "Pyon · Paused";
        };
        timer.Tick += Poll;
        timer.Start();
    }

    private async void Poll(object? sender, EventArgs args)
    {
        if (busy || !toggle.Checked || exiting) return;
        busy = true;
        int token = generation;
        bool muteAds = mute.Checked;
        try {
            var result = await Task.Run(() => scanner.Scan(muteAds, () => Volatile.Read(ref generation) == token));
            if (exiting) return;
            if (generation == token) status.Text = result.Message;
            if (result.Saved is int seconds) {
                totalResumed++;
                totalSeconds += seconds;
                ShowStats();
                Directory.CreateDirectory(Path.GetDirectoryName(file)!);
                File.WriteAllLines(StatsFile + ".tmp", new[] { totalResumed.ToString(), totalSeconds.ToString() });
                File.Move(StatsFile + ".tmp", StatsFile, true);
            }
            if (result.Clicked) {
                count.Text = $"Skip clicks: {++clicks}";
                Directory.CreateDirectory(Path.GetDirectoryName(file)!);
                File.WriteAllText(file, clicks.ToString());
            }
        } catch (Exception) {
            if (!exiting && generation == token) status.Text = "Could not complete check. Retrying…";
        } finally { busy = false; }
    }
    protected override void ExitThreadCore()
    {
        exiting = true;
        Interlocked.Increment(ref generation);
        timer.Dispose();
        icon.Visible = false;
        icon.Dispose();
        base.ExitThreadCore();
    }
}

internal sealed class Scanner
{
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd, out int pid);
    private readonly Rules rules = new();
    private readonly Savings savings = new();
    private int? confirmed;
    private readonly AdAudio audio = new();
    private readonly object gate = new();
    private AutomationElement? ownerPage, ownerButton;
    private string? ownerUrl;
    private IntPtr ownerWindow;

    private static bool VisibleButton(AutomationElement button) =>
        button.Current.ControlType == ControlType.Button && button.Current.IsEnabled &&
        !button.Current.IsOffscreen && !button.Current.BoundingRectangle.IsEmpty;

    private static bool VolumeTarget(AutomationElement button) =>
        button.Current.ControlType == ControlType.Button && button.Current.IsEnabled &&
        AdAudio.VolumeTarget(button.Current.Name, VisibleButton(button), button.Current.ClassName);

    private static bool PressVolume(AutomationElement? button, Sound expected, Func<bool> valid)
    {
        if (button == null || !VolumeTarget(button) ||
            !button.TryGetCurrentPattern(InvokePattern.Pattern, out var action) ||
            AdAudio.State(button.Current.Name) != expected || !valid()) return false;
        ((InvokePattern)action).Invoke();
        return true;
    }

    public void Stop()
    {
        lock (gate) {
            try {
                // On focus loss only the exact button we muted is eligible.
                if (audio.CanRestore(Environment.TickCount64) && ownerPage != null)
                    PressVolume(ownerButton, Sound.Muted, () => Address(ownerPage) == ownerUrl);
            } catch (Exception) { /* Browser or tab was closed. */ }
            finally {
                savings.Reset();
                audio.Reset();
                ownerButton = ownerPage = null;
                ownerUrl = null;
                ownerWindow = IntPtr.Zero;
            }
        }
    }

    private static IEnumerable<AutomationElement> Walk(AutomationElement root, int limit, Stopwatch watch)
    {
        var queue = new Queue<AutomationElement>();
        var walker = TreeWalker.ControlViewWalker;
        queue.Enqueue(root);
        while (queue.Count > 0 && watch.ElapsedMilliseconds < 1200) {
            var node = queue.Dequeue();
            if (node != root) {
                yield return node;
                var type = node.Current.ControlType;
                if (type == ControlType.Document || type == ControlType.Button || type == ControlType.Text ||
                    type == ControlType.Hyperlink || type == ControlType.Edit || type == ControlType.Tab) continue;
            }
            if (limit <= 0) continue;
            for (var child = walker.GetFirstChild(node); child != null; child = walker.GetNextSibling(child)) {
                queue.Enqueue(child);
                if (--limit <= 0 || watch.ElapsedMilliseconds >= 1200) break;
            }
        }
    }

    private static string? Address(AutomationElement document) =>
        document.TryGetCurrentPattern(ValuePattern.Pattern, out var value) ? ((ValuePattern)value).Current.Value : null;

    internal (string Message, bool Clicked, int? Saved) Scan(bool muteAds, Func<bool> enabled)
    {
        lock (gate) {
            if (!enabled()) return ("Paused", false, null);
            confirmed = null;
            var result = ScanWindow(muteAds, enabled);
            return (result.Message, result.Clicked, confirmed);
        }
    }

    private (string Message, bool Clicked) ScanWindow(bool muteAds, Func<bool> enabled)
    {
        var window = GetForegroundWindow();
        if (ownerPage != null && ownerWindow != window) Stop();
        if (window == IntPtr.Zero || GetWindowThreadProcessId(window, out int pid) == 0) return ("Waiting for a window", false);
        using var process = Process.GetProcessById(pid);
        if (process.ProcessName.ToLowerInvariant() is not ("chrome" or "msedge")) return ("Switch to Chrome or Edge", false);
        var watch = Stopwatch.StartNew();
        var browser = AutomationElement.FromHandle(window);
        foreach (var page in Walk(browser, 240, watch)) {
            if (page.Current.ControlType != ControlType.Document || page.Current.IsOffscreen) continue;
            var url = Address(page);
            if (ownerPage != null && (url != ownerUrl || !Automation.Compare(page, ownerPage))) Stop();
            if (!Rules.Video(url)) return ("Waiting for a verified YouTube URL", false);
            foreach (var player in Walk(page, 400, watch)) {
                if (player.Current.ControlType == ControlType.Document || player.Current.IsOffscreen ||
                    !Rules.Player(player.Current.Name, player.Current.AutomationId)) continue;
                ownerWindow = window;
                ownerPage = page;
                ownerUrl = url;
                // Give the player its own budget even on a long, busy watch page.
                var playerWatch = Stopwatch.StartNew();
                bool ad = AdAudio.AdShowing(player.Current.ClassName), playback = false;
                int? remaining = null;
                AutomationElement? skip = null;
                AutomationElement? volume = null;
                foreach (var button in Walk(player, 240, playerWatch)) {
                    var kind = button.Current.ControlType;
                    bool isButton = kind == ControlType.Button;
                    string name = button.Current.Name;
                    if (!ad && AdAudio.AdMarker(name) && !button.Current.IsOffscreen) ad = true;
                    if (savings.Pending && kind == ControlType.Slider && !button.Current.IsOffscreen &&
                        name.Trim().ToLowerInvariant() is "seek slider" or "进度条" or "播放進度") playback = true;
                    if ((isButton || kind == ControlType.Text) &&
                        Savings.PlaybackTimer(name) && !button.Current.IsOffscreen) {
                        remaining = Savings.Remaining(name) ?? remaining;
                        if (isButton || remaining.HasValue) playback = true;
                    }
                    if (!isButton) continue;
                    if (muteAds && AdAudio.State(name) != Sound.Unknown && VolumeTarget(button) &&
                        (volume == null || VisibleButton(button))) volume = button;
                    if (!Rules.Skip(name) || !button.Current.IsEnabled || button.Current.IsOffscreen ||
                        button.Current.BoundingRectangle.IsEmpty) continue;
                    skip = button;
                    if (ad && remaining.HasValue) break;
                }
                bool complete = playerWatch.ElapsedMilliseconds < 1200;
                // A partial scan can prove an ad is present, never that it ended.
                if (muteAds && skip == null && (ad || complete) && enabled() && GetForegroundWindow() == window) {
                    var state = volume == null ? Sound.Unknown : AdAudio.State(volume.Current.Name);
                    audio.Observe(ad, state, Environment.TickCount64, expected =>
                        PressVolume(volume, expected, () => Address(page) == url && !page.Current.IsOffscreen &&
                            !player.Current.IsOffscreen && Rules.Player(player.Current.Name, player.Current.AutomationId) &&
                            GetForegroundWindow() == window && enabled()));
                    if (!audio.OwnsMute) ownerButton = null;
                    else if (volume != null) ownerButton = volume;
                }
                if (skip != null) {
                    var button = skip;
                    if (!rules.Ready(Environment.TickCount64)) return ("Waiting before retry", false);
                    if (!button.TryGetCurrentPattern(InvokePattern.Pattern, out var action)) return ("Skip unavailable", false);
                    if (Address(page) != url || page.Current.IsOffscreen || player.Current.IsOffscreen ||
                        !Rules.Player(player.Current.Name, player.Current.AutomationId) || !Rules.Skip(button.Current.Name) ||
                        !button.Current.IsEnabled || button.Current.IsOffscreen || GetForegroundWindow() != window || !enabled())
                        return ("Page changed", false);
                    rules.Attempt(Environment.TickCount64);
                    ((InvokePattern)action).Invoke();
                    savings.Click(ad ? remaining : null, Environment.TickCount64);
                    return ("Clicked Skip", true);
                }
                if (complete) {
                    rules.Gone();
                    if (savings.Pending && enabled() && GetForegroundWindow() == window &&
                        !page.Current.IsOffscreen && !player.Current.IsOffscreen && Address(page) == url)
                        confirmed = savings.Confirm(ad, playback, Environment.TickCount64);
                }
                if (muteAds && audio.OwnsMute) return (ad ? "Ad muted" : "Restoring sound…", false);
                if (muteAds && ad && volume == null) return ("Ad detected · volume unavailable", false);
                return ("Waiting for a Skip button", false);
            }
            return ("Looking for the player", false);
        }
        return ("Waiting for browser controls", false);
    }
}
