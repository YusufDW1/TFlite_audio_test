import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:avatar_glow/avatar_glow.dart';
import '../controllers/realtime_audio_controller.dart';

class RealtimeAudioView extends GetView<RealtimeAudioController> {
  const RealtimeAudioView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Realtime Scanner')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Animasi Denyut Mic
              Obx(
                () => AvatarGlow(
                  animate: controller.isRecording.value,
                  glowColor: const Color(0xFF10B981),
                  duration: const Duration(milliseconds: 2000),
                  repeat: true,
                  child: Container(
                    width: 150,
                    height: 150,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: controller.isRecording.value
                          ? const Color(0xFF10B981).withOpacity(0.2)
                          : const Color(0xFF1E293B),
                      border: Border.all(
                        color: controller.isRecording.value
                            ? const Color(0xFF10B981)
                            : Colors.grey.shade800,
                        width: 3,
                      ),
                    ),
                    child: Icon(
                      controller.isRecording.value ? Icons.mic : Icons.mic_none,
                      size: 60,
                      color: controller.isRecording.value
                          ? const Color(0xFF10B981)
                          : Colors.grey,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 50),

              // Kartu Hasil Prediksi
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.2),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    const Text(
                      "Mendeteksi Suara:",
                      style: TextStyle(color: Colors.white54, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    Obx(
                      () => Text(
                        controller.predictedLabel.value,
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                          color:
                              controller.predictedLabel.value.contains("Tepuk")
                              ? Colors.blueAccent
                              : controller.predictedLabel.value.contains("Siul")
                              ? Colors.orangeAccent
                              : Colors.white,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Obx(
                      () => controller.confidence.value > 0
                          ? Column(
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      'Akurasi',
                                      style: TextStyle(color: Colors.white70),
                                    ),
                                    Text(
                                      '${(controller.confidence.value * 100).toStringAsFixed(1)}%',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: LinearProgressIndicator(
                                    value: controller.confidence.value,
                                    minHeight: 10,
                                    backgroundColor: Colors.grey.shade800,
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                          Color(0xFF10B981),
                                        ),
                                  ),
                                ),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 50),

              // Tombol Control
              Obx(
                () => ElevatedButton(
                  onPressed: controller.toggleRecording,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: controller.isRecording.value
                        ? Colors.redAccent
                        : const Color(0xFF3B82F6),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 40,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                    elevation: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        controller.isRecording.value
                            ? Icons.stop_rounded
                            : Icons.play_arrow_rounded,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        controller.isRecording.value
                            ? 'Hentikan Pemindaian'
                            : 'Mulai Memindai',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
