using System;
using System.Collections.Generic;
using System.Text.Json;
using AstroHybrid.App.Models;
using AstroHybrid.App.Services;

internal static class Program
{
    private static int cases;

    private static void Check(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static GpuAdapter Gpu(int series, int vram = 8192) => new GpuAdapter
    {
        Name = "NVIDIA GeForce RTX " + series + "70", Vendor = "NVIDIA", IsDiscrete = true,
        RtxSeries = series, VramMb = vram, SupportsDlss = true, SupportsReflex = true
    };

    private static void Main()
    {
        // Every saved resolution, all Ampere VRAM tiers, and invalid saved indices.
        foreach (int vram in new[] { 0, 4096, 6144, 8192, 10240, 12288, 24576 })
        foreach (int size in new[] { -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 99 })
        {
            var pc = new HardwareInfo { Gpus = { Gpu(30, vram) } };
            var settings = new AppSettings { Size = size, Lighting = 1, FrameGenMode = 2, FsrFrameGen = true };
            var normalized = new AppSettings { Size = size };
            normalized.NormalizeResolution();
            Check(Rtx30PerformanceProfile.TryApply(settings, pc), "Ampere profile unavailable");
            var result = AppSettings.ResolutionPresets[settings.Size];
            var original = AppSettings.ResolutionPresets[normalized.Size];
            Check(result.Width <= original.Width && result.Height <= original.Height, "Profile increased output resolution");
            Check(result.Height <= (vram <= 8192 ? 1080 : 1440), "VRAM output cap failed");
            Check(AppSettings.GetAspectRatio(settings.Size) == AppSettings.GetAspectRatio(normalized.Size), "Aspect changed");
            Check(settings.Fps == 5 && settings.Fixed1080p && settings.Lighting == 0, "Performance limits failed");
            Check(settings.Upscale == 1 && settings.DlssModel == 1 && settings.LowLatency, "DLSS/Reflex failed");
            Check(!settings.UpscaleAuto && !settings.FrameGenAuto && settings.FrameGenMode == 0 && !settings.FsrFrameGen, "Frame generation or auto selection overrode native profile");
            Check(settings.RealSpeed && settings.Speed == 0, "Real-time gameplay speed lost");
            string once = JsonSerializer.Serialize(settings);
            Rtx30PerformanceProfile.TryApply(settings, pc);
            Check(once == JsonSerializer.Serialize(settings), "Profile was not idempotent");
            settings.Sanitize(supportsDlss: true, supportsFrameGeneration: false, supportsReflex: true);
            Check(settings.Fps == 5 && settings.DlssModel == 1 && settings.Upscale == 1, "Sanitize discarded profile");
            cases++;
        }

        foreach (var pc in new HardwareInfo?[] { null, new HardwareInfo(),
            new HardwareInfo { Gpus = { Gpu(20) } }, new HardwareInfo { Gpus = { Gpu(40) } },
            new HardwareInfo { Gpus = { Gpu(50) } }, new HardwareInfo { Gpus = { new GpuAdapter { Vendor = "AMD", RtxSeries = 30 } } } })
        {
            var settings = new AppSettings { Lighting = 1, Fps = 1, Size = 9 };
            string before = JsonSerializer.Serialize(settings);
            Check(!Rtx30PerformanceProfile.TryApply(settings, pc), "Offered profile on unsupported hardware");
            Check(before == JsonSerializer.Serialize(settings), "Unsupported hardware settings changed");
            cases++;
        }

        var multi = new HardwareInfo { Gpus = { new GpuAdapter { Vendor = "Intel", IsIntegrated = true }, Gpu(30) } };
        Check(Rtx30PerformanceProfile.IsAvailable(multi), "Automatic discrete GPU choice failed");
        multi.SelectGpu(0);
        Check(!Rtx30PerformanceProfile.IsAvailable(multi), "Ignored selected integrated GPU");
        cases++;

        var preserved = new AppSettings { Controller = 2, RumblePercent = 37, TriggerStrength = 61,
            MotionControls = false, Language = 2, GameDumpPath = "owned-dump", Priority = "normal",
            CpPriority = 1, ShaderCache = false, HangWatchdog = true, VSync = false, Gpu = 1 };
        Rtx30PerformanceProfile.TryApply(preserved, new HardwareInfo { Gpus = { Gpu(30) } });
        Check(preserved.Controller == 2 && preserved.RumblePercent == 37 && preserved.TriggerStrength == 61 && !preserved.MotionControls, "Controller settings changed");
        Check(preserved.Language == 2 && preserved.GameDumpPath == "owned-dump" && preserved.Priority == "normal" && preserved.CpPriority == 1, "Unrelated settings changed");
        Check(!preserved.ShaderCache && preserved.HangWatchdog && !preserved.VSync && preserved.Gpu == 1, "System/display preferences changed");
        var restored = JsonSerializer.Deserialize<AppSettings>(JsonSerializer.Serialize(preserved))!;
        Check(restored.DlssModel == 1 && restored.Fixed1080p && restored.Fps == 5, "Profile did not survive settings round trip");
        cases++;

        var legacy = JsonSerializer.Deserialize<AppSettings>("{\"size\":3,\"fps\":0}")!;
        Check(legacy.DlssModel == 0 && !legacy.Fixed1080p && legacy.Fps == 0, "Legacy defaults changed without opt-in");
        cases++;
        foreach (int invalid in new[] { -1, 2, int.MaxValue })
        {
            var settings = new AppSettings { DlssModel = invalid };
            settings.Sanitize();
            Check(settings.DlssModel == 0, "Invalid DLSS model accepted");
            cases++;
        }

        // Simulate conflicting values inherited by the child process, then switch between every
        // upscaler. Only the selected upscaler may remain enabled; other preferences still work.
        var env = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            ["ASTROHYBRID_DLSS"] = "1", ["ASTROHYBRID_FSR"] = "1", ["ASTROHYBRID_XESS"] = "1",
            ["ASTROHYBRID_DLSSG"] = "1", ["ASTROHYBRID_LOW_LATENCY"] = "1",
            ["ASTROHYBRID_DLSS_QUALITY"] = "performance", ["ASTROHYBRID_DLSS_PRESET"] = "K",
            ["KYTY_BUFFER_RANGE_FIXES"] = "1"
        };
        foreach (int upscaler in new[] { 1, 2, 3, 0 })
        {
            var settings = new AppSettings { Upscale = upscaler };
            GraphicsEnvironment.ApplyFeatureSelection(env, settings);
            Check(env["ASTROHYBRID_DLSS"] == (upscaler == 1 ? "1" : "0"), "DLSS selection leaked");
            Check(env["ASTROHYBRID_FSR"] == (upscaler == 2 ? "1" : "0"), "FSR selection leaked");
            Check(env["ASTROHYBRID_XESS"] == (upscaler == 3 ? "1" : "0"), "XeSS selection leaked");
            Check(env["ASTROHYBRID_DLSSG"] == "0" && env["ASTROHYBRID_LOW_LATENCY"] == "0", "Inherited FG/Reflex overrode settings");
            Check(env["ASTROHYBRID_DLSS_QUALITY"] == "quality" && env["ASTROHYBRID_DLSS_PRESET"] == "default", "Inherited DLSS options overrode defaults");
            Check(env["KYTY_BUFFER_RANGE_FIXES"] == "1", "Stability option changed");
            cases++;
        }
        GraphicsEnvironment.ApplyFeatureSelection(env, preserved);
        Check(env["ASTROHYBRID_DLSS"] == "1" && env["ASTROHYBRID_FSR"] == "0" && env["ASTROHYBRID_XESS"] == "0", "Profile upscaler not exclusive");
        Check(env["ASTROHYBRID_DLSSG"] == "0" && env["ASTROHYBRID_LOW_LATENCY"] == "1", "Profile native/Reflex selection lost");
        Check(env["ASTROHYBRID_DLSS_PRESET"] == "K" && env["ASTROHYBRID_DLSS_QUALITY"] == "quality", "Profile DLSS selection lost");
        cases++;
        foreach (var mode in new[] { (0, "quality"), (1, "balanced"), (2, "performance"), (3, "dlaa"), (-1, "quality"), (99, "quality") })
        {
            GraphicsEnvironment.ApplyFeatureSelection(env, new AppSettings { Upscale = 1, DlssQuality = mode.Item1, FrameGenMode = 2, LowLatency = true });
            Check(env["ASTROHYBRID_DLSS_QUALITY"] == mode.Item2, "DLSS quality mapping failed");
            Check(env["ASTROHYBRID_DLSSG"] == "1" && env["ASTROHYBRID_LOW_LATENCY"] == "1", "Explicit FG/Reflex disabled");
            cases++;
        }
        Console.WriteLine($"PASS: {cases} RTX 30 profile cases (production settings and profile sources).");
    }
}
