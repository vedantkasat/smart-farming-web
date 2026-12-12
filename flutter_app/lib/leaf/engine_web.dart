import 'dart:js_interop';
import 'dart:typed_data';

@JS('leafModel.load')
external JSPromise<JSAny?> _load(JSString base);

@JS('leafModel.predict')
external JSPromise<JSFloat32Array> _predict(JSUint8Array bytes);

/// model.json and weights.json are served from web/model/ (links to the repo's
/// model/ folder), next to index.html, so they stay out of the Android bundle.
Future<void> load() async {
  await _load('model/'.toJS).toDart;
}

Future<List<double>> predict(Uint8List bytes) async {
  final r = await _predict(bytes.toJS).toDart;
  return r.toDart.map((e) => e.toDouble()).toList();
}
