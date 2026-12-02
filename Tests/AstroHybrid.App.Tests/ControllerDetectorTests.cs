using System;
using System.Reflection;
using System.Runtime.InteropServices;
using AstroHybrid.App.Services;
using AstroHybrid.App.Models;
using System.Text.Json;
using System.Collections.Generic;
using Xunit;

namespace AstroHybrid.App.Tests
{
    public sealed class ControllerDetectorTests
    {
        [Theory]
        [InlineData(0x1302)]
        [InlineData(0x1303)]
        [InlineData(0x1304)]
        [InlineData(0x1305)]
        public void SteamControllerIsRecognizedByUsbIdentity(int product)
        {
            var classify = typeof(ControllerDetector).GetMethod("ClassifyController", BindingFlags.NonPublic | BindingFlags.Static)!;
            var controller = (ControllerInfo)classify.Invoke(null, new object[]
                { "HID-compliant game controller", "id", "", (ushort)0x28DE, (ushort)product })!;
            Assert.Equal("Steam Controller", controller.Type);
            Assert.True(controller.HasMotionSensors);
            Assert.True(controller.HasHaptics);
            Assert.False(controller.HasTriggerEffects);
        }

        [Theory]
        [InlineData("HID\\VID_28DE&PID_1302", true)]
        [InlineData("hid\\vid_28de&pid_1303", true)]
        [InlineData("I: Bus=0003 Vendor=28de Product=1304 Version=0001", true)]
        [InlineData("HID\\VID_28DE&PID_1205", false)] // Deck
        [InlineData("HID\\VID_28DE&PID_11FF", false)] // Steam Input virtual Xbox
        [InlineData("HID\\VID_28DE&PID_1142", false)] // original controller
        [InlineData("HID\\VID_054C&PID_1302", false)]
        public void SteamDetectionDoesNotClaimOtherValveDevices(string identity, bool expected)
        {
            Assert.Equal(expected, ControllerProfiles.IsSteamController("HID device", identity));
        }

        [Fact]
        public void SteamProfileSurvivesSavingAndSanitizing()
        {
            var settings = JsonSerializer.Deserialize<AppSettings>("{\"pad\":5,\"padMotion\":false,\"rumblepct\":20}")!;
            settings.Sanitize();
            Assert.Equal(5, settings.Controller);
            Assert.Equal("steam", ControllerProfiles.ValueForIndex(settings.Controller));
            var reloaded = JsonSerializer.Deserialize<AppSettings>(JsonSerializer.Serialize(settings))!;
            Assert.Equal(5, reloaded.Controller);
            Assert.False(reloaded.MotionControls);
            Assert.Equal(20, reloaded.EffectiveRumblePercent);
            Assert.Equal(new[] { "auto", "ps", "xbox", "switch", "generic" }, new List<string>(ControllerProfiles.Values).GetRange(0, 5));
            Assert.Equal("auto", ControllerProfiles.ValueForIndex(-1));
            Assert.Equal("auto", ControllerProfiles.ValueForIndex(99));
        }

        [Fact]
        public void SteamProfileForwardsMotionAndAllowsExplicitOptOut()
        {
            var environment = ControllerProfiles.RuntimeEnvironment("steam", true);
            Assert.Equal("steam", environment["ASTROHYBRID_PAD_PREFER"]);
            Assert.Equal("1", environment["ASTROHYBRID_PAD_MOTION"]);
            Assert.Equal("0", ControllerProfiles.RuntimeEnvironment("steam", false)["ASTROHYBRID_PAD_MOTION"]);
            Assert.Equal("auto", ControllerProfiles.RuntimeEnvironment("invalid", false)["ASTROHYBRID_PAD_PREFER"]);
        }

        [Fact]
        public void WinMmCapabilitiesUseNativeLayoutAndPointerSizedId()
        {
            var detector = typeof(ControllerDetector);
            var caps = detector.GetNestedType("JOYCAPSW", BindingFlags.NonPublic)!;
            Assert.Equal(728, Marshal.SizeOf(caps));
            Assert.Equal(4, Marshal.OffsetOf(caps, "szPname").ToInt32());
            Assert.Equal(144, Marshal.OffsetOf(caps, "szRegKey").ToInt32());
            Assert.Equal(208, Marshal.OffsetOf(caps, "szOEMVxD").ToInt32());
            var method = detector.GetMethod("joyGetDevCapsW", BindingFlags.NonPublic | BindingFlags.Static)!;
            Assert.Equal(typeof(UIntPtr), method.GetParameters()[0].ParameterType);
            Assert.Equal(typeof(IntPtr), method.GetParameters()[1].ParameterType);
        }
    }
}
