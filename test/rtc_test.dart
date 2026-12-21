import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/engine/rtc.dart';

const _offer = 'v=0\r\n'
    'o=- 1 2 IN IP4 127.0.0.1\r\n'
    's=-\r\n'
    'm=audio 9 UDP/TLS/RTP/SAVPF 111 0\r\n'
    'a=rtpmap:111 opus/48000/2\r\n'
    'a=fmtp:111 minptime=10;useinbandfec=1\r\n'
    'a=rtpmap:0 PCMU/8000\r\n'
    'm=video 9 UDP/TLS/RTP/SAVPF 96 97 98\r\n'
    'a=rtpmap:96 VP8/90000\r\n'
    'a=rtpmap:97 rtx/90000\r\n'
    'a=fmtp:97 apt=96\r\n'
    'a=rtpmap:98 H264/90000\r\n'
    'a=fmtp:98 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e01f\r\n';

void main() {
  test('video codecs start fast and may send up to the chosen quality', () {
    final s = tuneSdp(_offer, VideoQuality.hd);
    expect(s, contains('a=fmtp:96 x-google-start-bitrate=2500;x-google-min-bitrate=1000;x-google-max-bitrate=4000'));
    expect(
        s,
        contains('a=fmtp:98 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e01f;'
            'x-google-start-bitrate=2500;x-google-min-bitrate=1000;x-google-max-bitrate=4000'));
    // Repair streams and other lines are left alone.
    expect(s, contains('a=fmtp:97 apt=96\r\n'));
    expect(s, contains('a=rtpmap:0 PCMU/8000\r\n'));
    expect(s.endsWith('\r\n'), isTrue);
    expect(s.contains('\n\n'), isFalse);
  });

  test('voice gets a higher Opus rate without losing its own settings', () {
    final s = tuneSdp(_offer, VideoQuality.hd);
    expect(s, contains('a=fmtp:111 minptime=10;maxaveragebitrate=48000;useinbandfec=1\r\n'));
    expect('useinbandfec'.allMatches(s).length, 1);
  });

  test('tuning twice changes nothing more', () {
    final once = tuneSdp(_offer, VideoQuality.fhd);
    expect(tuneSdp(once, VideoQuality.fhd), once);
    expect(once, contains('x-google-max-bitrate=8000'));
  });

  test('qualities and the camera request', () {
    expect(VideoQuality.of('nope'), VideoQuality.hd);
    expect(VideoQuality.of('fhd').width, 1920);
    expect(VideoQuality.of('sd').height, 480);
  });
}
