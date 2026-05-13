import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:file_picker/file_picker.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:typed_data';

class UploadAudioController extends GetxController {
  var selectedFileName = "Tidak ada file terpilih".obs;
  var predictedLabel = "Menunggu file...".obs;
  var confidence = 0.0.obs;

  Interpreter? _interpreter;
  List<String> _labels = [];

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
      print("Model and labels loaded successfully");
      print("Labels: $_labels");
    } catch (e) {
      print("Error loading model: $e");
      predictedLabel.value = "Gagal memuat model";
    }
  }

  Future<void> pickAndClassifyFile() async {
    if (_interpreter == null) {
      await _loadModel();
    }

    FilePickerResult? result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['wav'],
    );

    if (result != null) {
      File file = File(result.files.single.path!);
      selectedFileName.value = result.files.single.name;
      predictedLabel.value = "Menganalisis...";

      await _runInference(file);
    }
  }

  Future<void> _runInference(File file) async {
    try {
      // Pengecekan Ekstensi File
      String extension = file.path.split('.').last.toLowerCase();
      if (extension != 'wav') {
        predictedLabel.value = "Format harus .wav (Anda memilih .$extension)";
        Get.snackbar(
          "Format Salah",
          "AI ini hanya mendukung file .wav mentah. File .m4a/.mp3 tidak bisa dibaca langsung.",
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
        return;
      }

      Uint8List bytes = await file.readAsBytes();

      // Cari subchunk "data" (0x64 0x61 0x74 0x61) secara dinamis
      int dataOffset = -1;
      for (int i = 0; i < 200 && i < bytes.length - 4; i++) {
        if (bytes[i] == 0x64 && bytes[i+1] == 0x61 && bytes[i+2] == 0x74 && bytes[i+3] == 0x61) {
          dataOffset = i;
          break;
        }
      }
      
      int headerSize = (dataOffset != -1) ? dataOffset + 8 : 44;
      if (bytes.length <= headerSize) {
        predictedLabel.value = "File terlalu kecil";
        return;
      }

      ByteData byteData = ByteData.sublistView(bytes, headerSize);
      int numSamples = byteData.lengthInBytes ~/ 2;

      // Deteksi Sample Rate dan Channels secara dinamis
      int sampleRate = 44100;
      int channels = 1;
      int fmtOffset = -1;
      for (int i = 0; i < 100 && i < bytes.length - 4; i++) {
        if (bytes[i] == 0x66 &&
            bytes[i + 1] == 0x6D &&
            bytes[i + 2] == 0x74 &&
            bytes[i + 3] == 0x20) {
          fmtOffset = i;
          break;
        }
      }
      if (fmtOffset != -1 && fmtOffset + 16 <= bytes.length) {
        ByteData headerData = bytes.buffer.asByteData();
        // Berdasarkan standar WAV:
        // fmtOffset + 8  : AudioFormat (2 bytes)
        // fmtOffset + 10 : NumChannels (2 bytes)
        // fmtOffset + 12 : SampleRate (4 bytes)
        channels = headerData.getUint16(fmtOffset + 10, Endian.little);
        sampleRate = headerData.getUint32(fmtOffset + 12, Endian.little);
      }

      // Ambil input shape model
      var inputShape = _interpreter!.getInputTensor(0).shape;
      int inputSize = inputShape.reduce((a, b) => a * b);

      print("--- [INFO DEBUG UPLOAD] ---");
      print("File: ${file.path.split('/').last}");
      print("1. File Sample Rate: $sampleRate Hz");
      print("2. Channels: $channels (${channels == 2 ? 'Stereo' : 'Mono'})");
      print("3. Model Input Size: $inputSize samples");

      // Ambil seluruh data audio sebagai float
      // Jika stereo, kita rata-ratakan kedua channel-nya (Downmix to Mono)
      List<double> allSamples = [];
      if (channels == 2) {
        print("Downmixing Stereo to Mono...");
        for (int i = 0; i < numSamples; i += 2) {
          if (i * 2 + 2 <= byteData.lengthInBytes) {
            double left = byteData.getInt16(i * 2, Endian.little) / 32768.0;
            double right =
                byteData.getInt16((i + 1) * 2, Endian.little) / 32768.0;
            allSamples.add((left + right) / 2.0);
          }
        }
      } else {
        for (int i = 0; i < numSamples; i++) {
          allSamples.add(byteData.getInt16(i * 2, Endian.little) / 32768.0);
        }
      }

      // --- LOGIKA RESAMPLING SEDERHANA ---
      List<double> processedSamples = allSamples;
      if (sampleRate != 44100 && sampleRate > 0) {
        print("Resampling dari $sampleRate Hz ke 44100 Hz...");
        processedSamples = _resample(allSamples, sampleRate, 44100);
      }
      int totalProcessed = processedSamples.length;

      // --- LOGIKA MENCARI PUNCAK SUARA (PEAK DETECTION) ---
      int peakIndex = 0;
      double maxVal = 0;
      for (int i = 0; i < totalProcessed; i++) {
        double val = processedSamples[i].abs();
        if (val > maxVal) {
          maxVal = val;
          peakIndex = i;
        }
      }

      // --- MULTI-WINDOW INFERENCE ---
      // Kita coba 3 posisi berbeda di sekitar puncak untuk hasil terbaik
      List<int> offsets = [
        peakIndex - (inputSize ~/ 2), // Puncak di tengah
        peakIndex - (inputSize ~/ 10), // Puncak di awal
        peakIndex - (inputSize * 8 ~/ 10), // Puncak di akhir
      ];

      double bestScore = -1.0;
      int bestLabelIndex = -1;

      for (int startOffset in offsets) {
        int startIndex = startOffset;
        if (startIndex < 0) startIndex = 0;
        if (startIndex + inputSize > totalProcessed) {
          startIndex = totalProcessed - inputSize;
          if (startIndex < 0) startIndex = 0;
        }

        Float32List input = Float32List(inputSize);
        for (int i = 0; i < inputSize; i++) {
          if (startIndex + i < totalProcessed) {
            input[i] = processedSamples[startIndex + i];
          } else {
            input[i] = 0.0;
          }
        }

        var inputBuffer = input.reshape([1, inputSize]);
        var outputBuffer = [List.filled(_labels.length, 0.0)];
        _interpreter!.run(inputBuffer, outputBuffer);

        List<double> results = outputBuffer[0];
        for (int i = 0; i < results.length; i++) {
          if (results[i] > bestScore) {
            bestScore = results[i];
            bestLabelIndex = i;
          }
        }
      }

      if (bestLabelIndex != -1) {
        print("Final Decision: ${_labels[bestLabelIndex]} ($bestScore)");
      } else {
        print("Final Decision: No prediction made");
      }
      print("---------------------------");

      if (bestLabelIndex != -1 && bestScore > 0.3) {
        predictedLabel.value = _labels[bestLabelIndex];
        confidence.value = bestScore;
      } else {
        predictedLabel.value = "Tidak dapat diklasifikasi";
        confidence.value = 0.0;
      }
    } catch (e) {
      print("Error during inference: $e");
      predictedLabel.value = "Error analisis";
    }
  }

  List<double> _resample(List<double> data, int oldRate, int newRate) {
    if (oldRate == newRate) return data;
    double ratio = oldRate / newRate;
    int newLength = (data.length / ratio).floor();
    List<double> result = List.filled(newLength, 0.0);
    for (int i = 0; i < newLength; i++) {
      double oldPos = i * ratio;
      int index = oldPos.floor();
      double fraction = oldPos - index;
      if (index + 1 < data.length) {
        result[i] = data[index] * (1 - fraction) + data[index + 1] * fraction;
      } else {
        result[i] = data[index];
      }
    }
    return result;
  }

  @override
  void onClose() {
    _interpreter?.close();
    super.onClose();
  }
}
