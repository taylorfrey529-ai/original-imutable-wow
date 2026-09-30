#pragma once

#include "public.sdk/source/vst/vstsinglecomponenteffect.h"

namespace Steinberg::Vst {

class WowInCubase final : public SingleComponentEffect
{
public:
    WowInCubase() = default;
    static FUnknown* createInstance(void*) { return static_cast<IAudioProcessor*>(new WowInCubase); }

    tresult PLUGIN_API initialize(FUnknown* context) override;
    tresult PLUGIN_API process(ProcessData& data) override;
    tresult PLUGIN_API canProcessSampleSize(int32 symbolicSampleSize) override;
    tresult PLUGIN_API setBusArrangements(SpeakerArrangement* inputs, int32 numIns,
                                           SpeakerArrangement* outputs, int32 numOuts) override;
    IPlugView* PLUGIN_API createView(const char* name) override;
    tresult PLUGIN_API setState(IBStream* state) override;
    tresult PLUGIN_API getState(IBStream* state) override;
};

} // namespace Steinberg::Vst
