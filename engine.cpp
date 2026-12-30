// The whisper.cpp side of the test.
//   engine burn N                               keeps N threads busy until stopped
//   engine list                                 prints the graphics devices
//   engine run MODEL VAD THREADS CTX GPU        GPU: -1 = processor, else device number
// "run" reads "<language> <file>" lines and answers "<seconds>\t<text>" for each.
#include "ggml-backend.h"
#include "whisper.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>
#include <thread>
#include <vector>

static double now() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

static void log(ggml_log_level level, const char * text, void *) {
    if (level == GGML_LOG_LEVEL_ERROR || level == GGML_LOG_LEVEL_WARN) fputs(text, stderr);
}

int main(int argc, char ** argv) {
    const std::string mode = argc > 1 ? argv[1] : "";
    if (mode == "burn") {
        std::vector<std::thread> threads;
        for (int i = 0; i < atoi(argv[2]); i++) threads.emplace_back([] { volatile unsigned n = 0; for (;;) n = n + 1; });
        std::string line;
        std::getline(std::cin, line); // until the test closes our input
        std::_Exit(0);
    }
    whisper_log_set(log, nullptr);
    ggml_backend_load_all();
    if (mode == "list") {
        for (size_t i = 0, gpu = 0; i < ggml_backend_dev_count(); i++) {
            auto * dev = ggml_backend_dev_get(i);
            const auto type = ggml_backend_dev_type(dev);
            if (type != GGML_BACKEND_DEVICE_TYPE_GPU && type != GGML_BACKEND_DEVICE_TYPE_IGPU) continue;
            printf("%d\t%s\t%s\n", (int) gpu++, ggml_backend_dev_name(dev), ggml_backend_dev_description(dev));
        }
        return 0;
    }
    if (mode != "run" || argc != 7) return 2;
    const int threads = atoi(argv[4]), ctx_size = atoi(argv[5]), gpu = atoi(argv[6]);
    auto cparams = whisper_context_default_params();
    cparams.use_gpu = gpu >= 0;
    cparams.gpu_device = gpu < 0 ? 0 : gpu;
    double t = now();
    auto * ctx = whisper_init_from_file_with_params(argv[2], cparams);
    if (!ctx) return 3;
    printf("%.3f\tloaded\n", now() - t);
    fflush(stdout);
    std::string lang, path;
    while (std::cin >> lang >> path) {
        std::ifstream file(path, std::ios::binary);
        std::vector<char> raw((std::istreambuf_iterator<char>(file)), {});
        std::vector<float> pcm(raw.size() / 2);
        const auto * samples = reinterpret_cast<const short *>(raw.data());
        for (size_t i = 0; i < pcm.size(); i++) pcm[i] = samples[i] / 32768.0f;
        auto p = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH);
        p.beam_search.beam_size = 2;
        p.n_threads = threads;
        p.audio_ctx = ctx_size;
        p.translate = true;
        p.language = lang.c_str();
        p.no_context = true;
        p.temperature_inc = 0.4f;
        p.print_progress = p.print_realtime = p.print_timestamps = p.print_special = false;
        p.vad = true;
        p.vad_model_path = argv[3];
        p.vad_params.min_silence_duration_ms = 500;
        p.vad_params.speech_pad_ms = 400;
        t = now();
        if (whisper_full(ctx, p, pcm.data(), (int) pcm.size())) return 4;
        const double took = now() - t;
        std::string text;
        for (int i = 0; i < whisper_full_n_segments(ctx); i++) text += whisper_full_get_segment_text(ctx, i);
        for (auto & c : text) if (c == '\n' || c == '\t' || c == '\r') c = ' ';
        printf("%.3f\t%s\n", took, text.c_str());
        fflush(stdout);
    }
    std::_Exit(0); // some graphics drivers crash while cleaning up
}
