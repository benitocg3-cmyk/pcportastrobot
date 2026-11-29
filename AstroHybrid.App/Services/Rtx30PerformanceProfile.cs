using AstroHybrid.App.Models;

namespace AstroHybrid.App.Services
{
    // Explicit opt-in: existing saves and Best Settings retain their established defaults.
    internal static class Rtx30PerformanceProfile
    {
        internal static bool IsAvailable(HardwareInfo? hardware) =>
            hardware?.SelectedGpu?.Vendor == "NVIDIA" && hardware.RtxSeries == 30;

        internal static bool TryApply(AppSettings settings, HardwareInfo? hardware)
        {
            if (!IsAvailable(hardware)) return false;

            settings.NormalizeResolution();
            int aspect = AppSettings.GetAspectRatio(settings.Size);
            int vramMb = hardware!.SelectedGpu!.VramMb;
            // Small and unknown VRAM budgets use 1080p output. Larger Ampere cards may keep
            // 1440p output; the game's input is capped separately, including ultrawide builds.
            bool smallBudget = vramMb <= 8 * 1024;
            int cap = aspect == 32 ? (smallBudget ? 7 : 6)
                    : aspect == 21 ? (smallBudget ? 4 : 5)
                    : smallBudget ? 2 : 3;
            var current = AppSettings.ResolutionPresets[settings.Size];
            var maximum = AppSettings.ResolutionPresets[cap];
            if (current.Width > maximum.Width || current.Height > maximum.Height)
                settings.Size = cap;

            settings.Lighting = 0;
            settings.Fps = 5; // 60 FPS ceiling, not a promise of 60 FPS in demanding scenes.
            settings.Fixed1080p = true;
            settings.RealSpeed = true;
            settings.Speed = 0;
            settings.UpscaleAuto = false;
            settings.Upscale = 1;
            settings.DlssQuality = 0;
            settings.DlssModel = 1; // Preset K avoids the heavier FP8-oriented L/M models on Ampere.
            settings.LowLatency = true;
            settings.FrameGenAuto = false;
            settings.FrameGenMode = 0;
            settings.FsrFrameGen = false;
            return true;
        }
    }
}
