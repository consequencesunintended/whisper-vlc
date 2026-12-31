// Whisper Subtitles engine: whisper.cpp as a small program that helper.py talks to.
// Running apart from the helper, a graphics driver that crashes or hangs takes only
// this down, and the helper starts another one on the processor.
//
//   whisper-engine list                              prints the graphics devices
//   whisper-engine run MODEL VAD THREADS DEVICE      DEVICE: -1 = processor
//
// "run" says "ready" once the model is loaded, then answers requests on stdin:
//   <language> <translate|transcribe> <full|short> <samples>\n followed by 16 bit 16 kHz
//   mono audio. "short" is up to three times faster and translates a little worse.
// The language "auto" only asks which language it is. Answer lines, tab separated:
//   L <code>:<probability> ...                       for "auto", nothing if no speech
//   S <start ms> <end ms> <no speech> <mean log probability> <text>
//   E                                                end of the answer
#include "ggml-backend.h"
#include "whisper.h"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif

static void log(ggml_log_level level, const char * text, void *) {
    if (level == GGML_LOG_LEVEL_ERROR || level == GGML_LOG_LEVEL_WARN) fputs(text, stderr);
}

static std::vector<ggml_backend_dev_t> graphics() {
    std::vector<ggml_backend_dev_t> found; // in the order whisper.cpp numbers them
    for (size_t i = 0; i < ggml_backend_dev_count(); i++) {
        auto * dev = ggml_backend_dev_get(i);
        const auto type = ggml_backend_dev_type(dev);
        if (type == GGML_BACKEND_DEVICE_TYPE_GPU || type == GGML_BACKEND_DEVICE_TYPE_IGPU) found.push_back(dev);
    }
    return found;
}

int main(int argc, char ** argv) {
    whisper_log_set(log, nullptr);
    ggml_backend_load_all();
    if (argc == 2 && !strcmp(argv[1], "list")) {
        int n = 0;
        for (auto * dev : graphics())
            printf("%d\t%s\t%s\n", n++, ggml_backend_dev_type(dev) == GGML_BACKEND_DEVICE_TYPE_GPU ? "separate" : "built-in",
                   ggml_backend_dev_description(dev));
        return 0;
    }
    if (argc != 6 || strcmp(argv[1], "run")) return 2;
#ifdef _WIN32
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    const int threads = atoi(argv[4]), device = atoi(argv[5]);
    auto cparams = whisper_context_default_params();
    cparams.use_gpu = device >= 0;
    cparams.gpu_device = std::max(device, 0);
    auto * ctx = whisper_init_from_file_with_params(argv[2], cparams);
    // Tiny jobs: more threads would mostly wait for each other, very long on a busy computer.
    auto vparams = whisper_vad_default_context_params();
    vparams.n_threads = 1;
    auto * vad = whisper_vad_init_from_file_with_params(argv[3], vparams);
    if (!ctx || !vad) return 3;
    puts("ready");
    fflush(stdout);

    char header[128], lang[16], task[16], context[16];
    int count;
    while (fgets(header, sizeof header, stdin)) {
        if (sscanf(header, "%15s %15s %15s %d", lang, task, context, &count) != 4 || count < 0 || count > 60 * WHISPER_SAMPLE_RATE) return 4;
        std::vector<int16_t> raw(count);
        if (fread(raw.data(), 2, count, stdin) != (size_t) count) return 4;
        std::vector<float> pcm(count);
        for (int i = 0; i < count; i++) pcm[i] = raw[i] / 32768.0f;

        // Only from the first word to the last: Whisper makes things up in silence.
        auto v = whisper_vad_default_params();
        v.min_silence_duration_ms = 500;
        v.speech_pad_ms = 400;
        int from = 0, to = 0;
        if (auto * speech = whisper_vad_segments_from_samples(vad, v, pcm.data(), count)) {
            if (const int n = whisper_vad_segments_n_segments(speech)) {
                const float centi = WHISPER_SAMPLE_RATE / 100.0f; // times are in 1/100 s
                from = std::max(0, (int) (whisper_vad_segments_get_segment_t0(speech, 0) * centi));
                to = std::min(count, (int) (whisper_vad_segments_get_segment_t1(speech, n - 1) * centi));
            }
            whisper_vad_free_segments(speech);
        }
        if (to > from) {
            std::vector<float> part(pcm.begin() + from, pcm.begin() + to);
            const double seconds = part.size() / (double) WHISPER_SAMPLE_RATE;
            if (!strcmp(lang, "auto")) {
                std::vector<float> probs(whisper_lang_max_id() + 1);
                if (whisper_pcm_to_mel(ctx, part.data(), (int) part.size(), threads) ||
                    whisper_lang_auto_detect(ctx, 0, threads, probs.data()) < 0) return 5;
                printf("L");
                for (size_t i = 0; i < probs.size(); i++)
                    if (probs[i] > 0.001f) printf("\t%s:%.4f", whisper_lang_str((int) i), probs[i]);
                printf("\n");
            } else {
                auto p = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH);
                p.beam_search.beam_size = 5; // with 2 it gets stuck repeating itself more often
                p.n_threads = threads;
                p.language = lang;
                p.translate = !strcmp(task, "translate");
                p.no_context = true;
                p.suppress_nst = true;
                p.print_progress = p.print_realtime = p.print_timestamps = p.print_special = false;
                // Whisper looks at 30 s, mostly silence here. It was made that way, but can
                // do with less: a second is 50 steps.
                if (!strcmp(context, "short")) p.audio_ctx = std::min(whisper_n_audio_ctx(ctx), std::max(512, (int) (seconds * 50) + 128));
                p.temperature_inc = 0.6f; // one retry instead of five, and no endless
                p.max_tokens = 30 + (int) (seconds * 12); // repetition, to stay on time
                if (whisper_full(ctx, p, part.data(), (int) part.size())) return 5;
                const int64_t offset = from * 1000LL / WHISPER_SAMPLE_RATE;
                for (int i = 0; i < whisper_full_n_segments(ctx); i++) {
                    std::string text = whisper_full_get_segment_text(ctx, i);
                    for (auto & c : text) if ((unsigned char) c < 32) c = ' ';
                    double sum = 0;
                    int n = 0;
                    for (int t = 0; t < whisper_full_n_tokens(ctx, i); t++)
                        if (whisper_full_get_token_id(ctx, i, t) < whisper_token_eot(ctx)) {
                            sum += whisper_full_get_token_data(ctx, i, t).plog;
                            n++;
                        }
                    printf("S\t%lld\t%lld\t%.3f\t%.3f\t%s\n", (long long) (offset + 10 * whisper_full_get_segment_t0(ctx, i)),
                           (long long) (offset + 10 * whisper_full_get_segment_t1(ctx, i)),
                           whisper_full_get_segment_no_speech_prob(ctx, i), n ? sum / n : 0.0, text.c_str());
                }
            }
        }
        puts("E");
        fflush(stdout);
    }
    fflush(stdout);
    std::_Exit(0); // some graphics drivers crash while cleaning up
}
