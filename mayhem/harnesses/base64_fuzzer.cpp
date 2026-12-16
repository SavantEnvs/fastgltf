// fastgltf::base64::decode / encode. decode() is the public entry point that takes an
// arbitrary string (data URIs are decoded through it); a successful decode is
// re-encoded and decoded again and must round-trip, and encode() of the raw input
// must decode back to the input.
#include <cstdint>
#include <cstring>
#include <string_view>

#include <fastgltf/base64.hpp>

#include "../../tests/fuzz/fuzz_helper.hpp"

extern "C" int LLVMFuzzerTestOneInput(const std::uint8_t* data, std::size_t size) {
	const std::string_view str(reinterpret_cast<const char*>(data), size);
	auto decoded = fastgltf::base64::decode(str);
	if (decoded.error() == fastgltf::Error::None) {
		auto re = fastgltf::base64::encode(decoded->data(), decoded->size());
		auto again = fastgltf::base64::decode(re);
		FUZZ_CHECK(again.error() == fastgltf::Error::None);
		FUZZ_CHECK(again->size() == decoded->size());
		FUZZ_CHECK(decoded->size() == 0 || std::memcmp(again->data(), decoded->data(), decoded->size()) == 0);
	}

	// decode() rejects strings shorter than 4 characters by contract, so the empty input,
	// whose encoding is "", has no round trip to check.
	if (size == 0)
		return 0;
	auto enc = fastgltf::base64::encode(data, size);
	auto dec = fastgltf::base64::decode(enc);
	FUZZ_CHECK(dec.error() == fastgltf::Error::None);
	FUZZ_CHECK(dec->size() == size);
	FUZZ_CHECK(std::memcmp(dec->data(), data, size) == 0);
	return 0;
}
