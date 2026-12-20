// SPDX-License-Identifier: GPL-3.0-or-later
// Offline TS -> MP4. Copy packets; never encode or access a network protocol.
#ifdef PV_LOCAL_TS
#include <libavformat/avformat.h>
#include <libavcodec/packet.h>
#include <libavutil/mathematics.h>
#include <stdlib.h>

int PVRemuxTS(const char *src, const char *dst) {
    AVFormatContext *in = NULL, *out = NULL;
    AVPacket *pkt = av_packet_alloc();
    int *map = NULL, result = -1, video = -1, audio = -1, sawVideo = 0, sawAudio = 0;
    const AVInputFormat *ts = av_find_input_format("mpegts");
    if (!pkt || !ts || !src || !dst || *src != '/' || *dst != '/') goto done;
    if (avformat_open_input(&in,src,ts,NULL) < 0 || avformat_find_stream_info(in,NULL) < 0) goto done;
    if (!in->nb_streams || in->nb_streams > 128 || avformat_alloc_output_context2(&out,NULL,"mp4",dst) < 0 || !out) goto done;
    map = calloc(in->nb_streams,sizeof(int));
    if (!map) goto done;
    const unsigned streams = in->nb_streams;
    for (unsigned i=0;i<streams;i++) {
        map[i] = -1;
        AVStream *s = in->streams[i];
        if (s->codecpar->codec_type == AVMEDIA_TYPE_VIDEO && video < 0) video = (int)i;
        else if (s->codecpar->codec_type == AVMEDIA_TYPE_AUDIO && audio < 0) audio = (int)i;
        else continue;
        AVStream *target = avformat_new_stream(out,NULL);
        if (!target || avcodec_parameters_copy(target->codecpar,s->codecpar) < 0) goto done;
        target->codecpar->codec_tag = 0;
        target->time_base = s->time_base;
        map[i] = target->index;
    }
    if (video < 0 || avio_open(&out->pb,dst,AVIO_FLAG_WRITE) < 0 || avformat_write_header(out,NULL) < 0) goto done;
    int status;
    while ((status=av_read_frame(in,pkt)) >= 0) {
        int id = pkt->stream_index;
        if (id >= 0 && (unsigned)id < streams && map[id] >= 0) {
            if (pkt->flags & AV_PKT_FLAG_CORRUPT) goto done;
            AVStream *stream = out->streams[map[id]];
            // MPEG-TS frequently starts above zero. Preserve the relative A/V offset.
            if (in->start_time != AV_NOPTS_VALUE) {
                int64_t origin = av_rescale_q(in->start_time,AV_TIME_BASE_Q,in->streams[id]->time_base);
                if (pkt->pts != AV_NOPTS_VALUE) pkt->pts -= origin;
                if (pkt->dts != AV_NOPTS_VALUE) pkt->dts -= origin;
            }
            av_packet_rescale_ts(pkt,in->streams[id]->time_base,stream->time_base);
            pkt->stream_index = stream->index;
            pkt->pos = -1;
            if (av_interleaved_write_frame(out,pkt) < 0) goto done;
            if (id == video) sawVideo = 1;
            if (id == audio) sawAudio = 1;
        }
        av_packet_unref(pkt);
    }
    if (status == AVERROR_EOF && sawVideo && (audio < 0 || sawAudio) && av_write_trailer(out) >= 0 && !out->pb->error)
        result = 0;
done:
    free(map);
    av_packet_free(&pkt);
    avformat_close_input(&in);
    if (out && out->pb && avio_closep(&out->pb) < 0) result = -1;
    avformat_free_context(out);
    return result;
}
#endif
