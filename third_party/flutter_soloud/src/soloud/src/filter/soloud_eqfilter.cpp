/*
SoLoud audio engine
Copyright (c) 2013-2020 Jari Komppa

This software is provided 'as-is', without any express or implied
warranty. In no event will the authors be held liable for any damages
arising from the use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

   1. The origin of this software must not be misrepresented; you must not
   claim that you wrote the original software. If you use this software
   in a product, an acknowledgment in the product documentation would be
   appreciated but is not required.

   2. Altered source versions must be plainly marked as such, and must not be
   misrepresented as being the original software.

   3. This notice may not be removed or altered from any source
   distribution.
*/

/* ALTERED for RemoteTunes: eight peaking filters in place of the FFT equalizer (see soloud_eqfilter.h). */

#include <math.h>
#include <string.h>
#include "soloud.h"
#include "soloud_eqfilter.h"


namespace SoLoud
{
	// The middle of each band (Hz). The app's studioEqPoints are the same.
	static const float EQ_CENTERS[8] = { 45.0f, 100.0f, 230.0f, 500.0f, 1100.0f, 2400.0f, 5300.0f, 12000.0f };
	static const float EQ_Q = 1.4f;

	EqFilterInstance::EqFilterInstance(EqFilter *aParent)
	{
		initParams(9);
		for (int i = 0; i < 8; i++)
		{
			mParam[i + 1] = aParent->mVolume[i];
			mMadeFor[i] = -1.0f;
		}
		mMadeRate = 0.0f;
		memset(mState, 0, sizeof(mState));
	}

	void EqFilterInstance::filterChannel(float *aBuffer, unsigned int aSamples, float aSamplerate, time aTime, unsigned int aChannel, unsigned int /*aChannels*/)
	{
		if (aChannel == 0)
		{
			updateParams(aTime);
			// The peaking filter of the Audio EQ Cookbook (R. Bristow-Johnson), made again only when a gain changes.
			for (int b = 0; b < 8; b++)
			{
				float gain = mParam[b + 1];
				if (gain == mMadeFor[b] && aSamplerate == mMadeRate) continue;
				mMadeFor[b] = gain;
				float amp = sqrtf(gain < 0.05f ? 0.05f : gain);
				float freq = EQ_CENTERS[b] < aSamplerate * 0.45f ? EQ_CENTERS[b] : aSamplerate * 0.45f;
				float w = 2.0f * 3.14159265358979f * freq / aSamplerate;
				float alpha = sinf(w) / (2.0f * EQ_Q);
				float c = cosf(w);
				float a0 = 1.0f + alpha / amp;
				mCoeff[b][0] = (1.0f + alpha * amp) / a0;
				mCoeff[b][1] = (-2.0f * c) / a0;
				mCoeff[b][2] = (1.0f - alpha * amp) / a0;
				mCoeff[b][3] = (-2.0f * c) / a0;
				mCoeff[b][4] = (1.0f - alpha / amp) / a0;
			}
			mMadeRate = aSamplerate;
		}
		if (aChannel >= MAX_CHANNELS) return;
		const float wet = mParam[0];
		for (unsigned int i = 0; i < aSamples; i++)
		{
			float x = aBuffer[i];
			float y = x;
			for (int b = 0; b < 8; b++)
			{
				const float *k = mCoeff[b];
				float *z = mState[aChannel][b];
				float out = k[0] * y + z[0];
				z[0] = k[1] * y - k[3] * out + z[1];
				z[1] = k[2] * y - k[4] * out;
				y = out;
			}
			aBuffer[i] = x + (y - x) * wet;
		}
		// Very small numbers left ringing in silence are slow on some processors.
		for (int b = 0; b < 8; b++)
		{
			for (int j = 0; j < 2; j++)
			{
				if (fabsf(mState[aChannel][b][j]) < 1e-20f) mState[aChannel][b][j] = 0.0f;
			}
		}
	}

	result EqFilter::setParam(unsigned int aBand, float aVolume)
	{
		if (aBand < BAND1 || aBand > BAND8) return INVALID_PARAMETER;
		if (aVolume < getParamMin(BAND1) || aVolume > getParamMax(BAND1))
			return INVALID_PARAMETER;

		mVolume[aBand - BAND1] = aVolume;
		return SO_NO_ERROR;
	}

	int EqFilter::getParamCount()
	{
		return 9;
	}

	const char* EqFilter::getParamName(unsigned int aParamIndex)
	{
		switch (aParamIndex)
		{
		case BAND1: return "Band 1";
		case BAND2: return "Band 2";
		case BAND3: return "Band 3";
		case BAND4: return "Band 4";
		case BAND5: return "Band 5";
		case BAND6: return "Band 6";
		case BAND7: return "Band 7";
		case BAND8: return "Band 8";
		}
		return "Wet";
	}

	unsigned int EqFilter::getParamType(unsigned int aParamIndex)
	{
		return FLOAT_PARAM;
	}

	float EqFilter::getParamMax(unsigned int aParamIndex)
	{
		if (aParamIndex == 0)
			return 1;
		return 4;
	}

	float EqFilter::getParamMin(unsigned int aParamIndex)
	{
		return 0;
	}

	EqFilter::EqFilter()
	{
		for (int i = 0; i < 8; i++)
			mVolume[i] = 1;
	}

	FilterInstance *EqFilter::createInstance()
	{
		return new EqFilterInstance(this);
	}
}
