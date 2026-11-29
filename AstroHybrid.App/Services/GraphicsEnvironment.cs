using System.Collections.Generic;
using AstroHybrid.App.Models;

namespace AstroHybrid.App.Services
{
    internal static class GraphicsEnvironment
    {
        // Always write enabled and disabled states. ProcessStartInfo inherits Windows variables,
        // which must not silently select another upscaler or enable frame generation.
        internal static void ApplyFeatureSelection(IDictionary<string, string> env, AppSettings settings)
        {
            env["ASTROHYBRID_DLSS"] = settings.Upscale == 1 ? "1" : "0";
            env["ASTROHYBRID_FSR"] = settings.Upscale == 2 ? "1" : "0";
            env["ASTROHYBRID_XESS"] = settings.Upscale == 3 ? "1" : "0";
            env["ASTROHYBRID_DLSSG"] = settings.FrameGenMode != 0 ? "1" : "0";
            env["ASTROHYBRID_LOW_LATENCY"] = settings.LowLatency ? "1" : "0";
            env["ASTROHYBRID_DLSS_PRESET"] = settings.DlssModel == 1 ? "K" : "default";
            var qualities = new[] { "quality", "balanced", "performance", "dlaa" };
            env["ASTROHYBRID_DLSS_QUALITY"] = settings.DlssQuality >= 0 && settings.DlssQuality < qualities.Length
                ? qualities[settings.DlssQuality] : qualities[0];
        }
    }
}
