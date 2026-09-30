#include "wow_plugin.h"
#include "wow_view.h"
#include "version.h"

#include "pluginterfaces/base/ibstream.h"
#include "pluginterfaces/gui/iplugview.h"
#include "public.sdk/source/main/pluginfactory.h"
#include "public.sdk/source/vst/vstaudioprocessoralgo.h"

#include <algorithm>
#include <cstring>

namespace Steinberg::Vst {
namespace {

template <typename Sample>
void copyAudio(Sample** inputs, Sample** outputs, int32 channels, int32 samples)
{
    for (int32 ch = 0; ch < channels; ++ch)
    {
        Sample* in = inputs[ch];
        Sample* out = outputs[ch];
        if (!out) continue;
        if (!in)
        {
            for (int32 i = 0; i < samples; ++i) out[i] = static_cast<Sample>(0);
            continue;
        }
        if (in == out) continue;
        for (int32 i = 0; i < samples; ++i) out[i] = in[i];
    }
}

} // namespace

tresult PLUGIN_API WowInCubase::initialize(FUnknown* context)
{
    const tresult result = SingleComponentEffect::initialize(context);
    if (result != kResultOk) return result;
    addAudioInput(STR16("Stereo In"), SpeakerArr::kStereo);
    addAudioOutput(STR16("Stereo Out"), SpeakerArr::kStereo);
    return kResultOk;
}

tresult PLUGIN_API WowInCubase::process(ProcessData& data)
{
    if (data.numInputs <= 0 || data.numOutputs <= 0 || data.numSamples <= 0)
        return kResultOk;

    const int32 channels = std::min(data.inputs[0].numChannels, data.outputs[0].numChannels);
    if (channels <= 0) return kResultOk;

    if (data.symbolicSampleSize == kSample64)
        copyAudio(data.inputs[0].channelBuffers64, data.outputs[0].channelBuffers64, channels, data.numSamples);
    else
        copyAudio(data.inputs[0].channelBuffers32, data.outputs[0].channelBuffers32, channels, data.numSamples);

    data.outputs[0].silenceFlags = data.inputs[0].silenceFlags;
    return kResultOk;
}

tresult PLUGIN_API WowInCubase::canProcessSampleSize(int32 symbolicSampleSize)
{
    return (symbolicSampleSize == kSample32 || symbolicSampleSize == kSample64) ? kResultTrue : kResultFalse;
}

tresult PLUGIN_API WowInCubase::setBusArrangements(SpeakerArrangement* inputs, int32 numIns,
                                                     SpeakerArrangement* outputs, int32 numOuts)
{
    if (numIns != 1 || numOuts != 1) return kResultFalse;
    const int32 inChannels = SpeakerArr::getChannelCount(inputs[0]);
    const int32 outChannels = SpeakerArr::getChannelCount(outputs[0]);
    if (inChannels != outChannels || (inChannels != 1 && inChannels != 2)) return kResultFalse;

    auto* inBus = FCast<AudioBus>(audioInputs.at(0));
    auto* outBus = FCast<AudioBus>(audioOutputs.at(0));
    if (!inBus || !outBus) return kResultFalse;
    inBus->setArrangement(inputs[0]);
    outBus->setArrangement(outputs[0]);
    inBus->setName(inChannels == 1 ? STR16("Mono In") : STR16("Stereo In"));
    outBus->setName(outChannels == 1 ? STR16("Mono Out") : STR16("Stereo Out"));
    return kResultTrue;
}

IPlugView* PLUGIN_API WowInCubase::createView(const char* name)
{
    if (name && FIDStringsEqual(name, ViewType::kEditor))
        return new WowView();
    return nullptr;
}

tresult PLUGIN_API WowInCubase::setState(IBStream* /*state*/)
{
    return kResultOk;
}

tresult PLUGIN_API WowInCubase::getState(IBStream* /*state*/)
{
    return kResultOk;
}

} // namespace Steinberg::Vst

using namespace Steinberg;
using namespace Steinberg::Vst;

BEGIN_FACTORY_DEF(stringCompanyName, stringCompanyWeb, stringCompanyEmail)
    DEF_CLASS2(INLINE_UID(0x529C0B20, 0x0B6E4D9A, 0xA5F4D125, 0xC0BA5E01),
               PClassInfo::kManyInstances,
               kVstAudioEffectClass,
               "WoW in Cubase",
               0,
               "Fx|Tools",
               FULL_VERSION_STR,
               kVstVersionString,
               WowInCubase::createInstance)
END_FACTORY
