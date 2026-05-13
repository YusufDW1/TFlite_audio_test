import 'dart:async';
import 'package:get/get.dart';
import 'package:record/record.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:typed_data';

class RealtimeAudioController extends GetxController {
  var isRecording = false.obs;
  var predictedLabel = "Diam".obs;
  var confidence = 0.0.obs;

  Interpreter? _interpreter;
  List<String> _labels = [];
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _audioStreamSubscription;
  
  // Buffer untuk menyimpan data audio sementara
  List<double> _audioBuffer = [];
  int _requiredInputSize = 0;

  @override
  void onInit() {
    super.onInit();
    _loadModel();
  }

  Future<void> _loadModel() async {
    try {
      _interpreter = await Interpreter.fromAsset(
        'assets/ml/soundclassifier_with_metadata.tflite',
      );
      final labelsData = await rootBundle.loadString('assets/ml/labels.txt');
      _labels = labelsData
          .split('\n')
          .where((line) => line.trim().isNotEmpty)
          .map((line) => line.split(' ').sublist(1).join(' '))
          .toList();
      
      var inputShape = _interpreter!.getInputTensor(0).shape;
      _requiredInputSize = inputShape.reduce((a, b) => a * b);
      
      print("Model loaded. Required input size: $_requiredInputSize");
    } catch (e) {
      print("Error loading model: $e");
      predictedLabel.value = "Gagal memuat model";
    }
  }

  Future<void> toggleRecording() async {
    if (isRecording.value) {
      await stopRecording();
    } else {
      await startRecording();
    }
  }

  Future<void> startRecording() async {
    try {
      if (await Permission.microphone.request().isGranted) {
        if (_interpreter == null) await _loadModel();

        // Mencoba menggunakan 44100Hz karena banyak model Teachable Machine menggunakan ini.
        // Jika model Anda menggunakan 16000Hz, Anda mungkin perlu mengubahnya kembali.
        const config = RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 44100, 
          numChannels: 1,
        );

        final stream = await _recorder.startStream(config);
        isRecording.value = true;
        _audioBuffer.clear();

        _audioStreamSubscription = stream.listen((Uint8List data) {
          _processAudioChunk(data);
        });
      } else {
        Get.snackbar("Error", "Izin mikrofon ditolak");
      }
    } catch (e) {
      print("Error starting record: $e");
      isRecording.value = false;
    }
  }

  void _processAudioChunk(Uint8List data) {
    // Konversi bytes (PCM 16-bit, Little Endian) ke float32 [-1.0, 1.0]
    // Menggunakan ByteData untuk menghindari masalah alignment
    ByteData byteData = ByteData.sublistView(data);
    for (int i = 0; i < byteData.lengthInBytes; i += 2) {
      if (i + 1 < byteData.lengthInBytes) {
        int sample = byteData.getInt16(i, Endian.little);
        _audioBuffer.add(sample / 32768.0);
      }
    }

    // Jika buffer sudah mencapai ukuran yang dibutuhkan, jalankan inferensi
    if (_audioBuffer.length >= _requiredInputSize) {
      // Ambil slice terakhir sesuai ukuran input (sliding window)
      List<double> input = _audioBuffer.sublist(
        _audioBuffer.length - _requiredInputSize,
      );
      
      _runInference(input);
      
      // Hapus data lama agar buffer tidak membesar tanpa batas
      // Kita sisakan sedikit untuk sliding window yang mulus
      if (_audioBuffer.length > _requiredInputSize * 2) {
        _audioBuffer = _audioBuffer.sublist(_audioBuffer.length - _requiredInputSize);
      }
    }
  }

  void _runInference(List<double> input) {
    try {
      // Konversi ke Float32List dan pastikan shape sesuai [1, samples]
      var inputFloat32 = Float32List.fromList(input);
      var inputBuffer = inputFloat32.reshape([1, _requiredInputSize]);
      
      var outputBuffer = [List.filled(_labels.length, 0.0)];

      _interpreter!.run(inputBuffer, outputBuffer);

      List<double> results = outputBuffer[0];
      double maxScore = -1.0;
      int maxIndex = -1;

      for (int i = 0; i < results.length; i++) {
        if (results[i] > maxScore) {
          maxScore = results[i];
          maxIndex = i;
        }
      }

      print("Inference: ${_labels[maxIndex]} ($maxScore)");

      if (maxIndex != -1 && maxScore > 0.4) { // Menaikkan threshold sedikit
        predictedLabel.value = _labels[maxIndex];
        confidence.value = maxScore;
      }
    } catch (e) {
      print("Inference error: $e");
    }
  }

  Future<void> stopRecording() async {
    await _audioStreamSubscription?.cancel();
    await _recorder.stop();
    isRecording.value = false;
    predictedLabel.value = "Diam";
    confidence.value = 0.0;
    _audioBuffer.clear();
  }

  @override
  void onClose() {
    _audioStreamSubscription?.cancel();
    _recorder.dispose();
    _interpreter?.close();
    super.onClose();
  }
}
