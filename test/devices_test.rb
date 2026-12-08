require_relative "test_helper"

class DevicesTest < Minitest::Test
  V = Livestream::Devices::Video
  A = Livestream::Devices::Audio

  def cam_link = V.new(path: "/dev/v4l/by-id/usb-Elgato_Cam_Link_4K_1-video-index0", name: "Cam Link 4K")
  def stick = V.new(path: "/dev/v4l/by-id/usb-MACROSILICON_USB_Video-video-index0", name: "USB Video")

  def test_one_device_is_the_camera_and_slides_come_from_screen_sharing
    assert_equal [cam_link, nil], Livestream::Devices.assign([cam_link])
  end

  def test_a_second_device_brings_in_the_slides
    assert_equal [cam_link, stick], Livestream::Devices.assign([stick, cam_link])
  end

  def test_ninja_ignores_the_second_device
    assert_equal [cam_link, nil], Livestream::Devices.assign([stick, cam_link], slides: "ninja")
  end

  def test_swap
    assert_equal [stick, cam_link], Livestream::Devices.assign([stick, cam_link], swap: true)
  end

  def test_never_picks_a_laptop_webcam
    webcam = V.new(path: "/dev/v4l/by-id/usb-Shinetech_ASUS_FHD_webcam-video-index0", name: "ASUS FHD webcam: ASUS IR camera")
    assert_equal [nil, nil], Livestream::Devices.assign([webcam])
    assert_equal [cam_link, nil], Livestream::Devices.assign([webcam, cam_link])
  end

  def test_no_devices
    assert_equal [nil, nil], Livestream::Devices.assign([])
  end

  def test_prefers_the_camera_audio
    sources = [A.new(name: "alsa_input.pci-0000_c4_00.6.analog-stereo", description: "Laptop"),
               A.new(name: "alsa_input.usb-Elgato_Cam_Link_4K_1-03.analog-stereo", description: "Cam Link"),
               A.new(name: "alsa_input.usb-Behringer_FLOW_8-00.Recording__Mic1__source", description: "FLOW 8")]
    assert_equal ["alsa_input.usb-Elgato_Cam_Link_4K_1-03.analog-stereo", true], Livestream::Devices.microphone(sources)
    assert_equal "alsa_input.usb-Elgato_Cam_Link_4K_1-03.analog-stereo", Livestream::Devices.camera_audio(sources)
  end

  def test_falls_back_to_a_usb_audio_interface
    sources = [A.new(name: "alsa_input.pci-0000_c4_00.6.analog-stereo", description: "Laptop"),
               A.new(name: "alsa_input.usb-Behringer_FLOW_8-00.Recording__Mic1__source", description: "FLOW 8")]
    assert_equal ["alsa_input.usb-Behringer_FLOW_8-00.Recording__Mic1__source", false], Livestream::Devices.microphone(sources)
  end

  def test_falls_back_to_the_default_input
    assert_equal ["default", false], Livestream::Devices.microphone([])
  end
end
