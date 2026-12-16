// Load a glTF/GLB document from disk the way applications do: through
// GltfFileStream and MappedGltfFile, with LoadExternalBuffers|LoadExternalImages so
// relative URIs are resolved against the document's directory.
//
// State kept on purpose: a private scratch directory (mkdtemp under $TMPDIR) created
// once. It holds a fixed 64-byte buffer.bin and image.png that a document may reference;
// both are rewritten before every input, and the input file is rewritten each time and
// removed afterwards, so each input's result depends only on that input.
#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>

#include <unistd.h>

#include <fastgltf/core.hpp>

namespace fs = std::filesystem;

namespace {
fs::path scratch;

void writeFile(const fs::path& p, const void* d, std::size_t n) {
	std::ofstream f(p, std::ios::binary | std::ios::trunc);
	f.write(static_cast<const char*>(d), static_cast<std::streamsize>(n));
}
} // namespace

extern "C" int LLVMFuzzerInitialize(int*, char***) {
	const char* tmp = std::getenv("TMPDIR");
	std::string templ = std::string(tmp && *tmp ? tmp : "/tmp") + "/fastgltf_file_fuzzer.XXXXXX";
	if (!mkdtemp(templ.data()))
		std::abort();
	scratch = templ;
	return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const std::uint8_t* data, std::size_t size) {
	if (scratch.empty())
		LLVMFuzzerInitialize(nullptr, nullptr); // standalone drivers may not call it
	std::uint8_t fixed[64];
	for (int i = 0; i < 64; ++i)
		fixed[i] = static_cast<std::uint8_t>(i * 7);
	writeFile(scratch / "buffer.bin", fixed, sizeof fixed);
	writeFile(scratch / "image.png", fixed, sizeof fixed);
	const auto input = scratch / "input.gltf";
	writeFile(input, data, size);

	constexpr auto options = fastgltf::Options::AllowDouble |
		fastgltf::Options::LoadExternalBuffers | fastgltf::Options::LoadExternalImages |
		fastgltf::Options::DecomposeNodeMatrices | fastgltf::Options::GenerateMeshIndices;
	fastgltf::Parser parser(~fastgltf::Extensions::None);

	{
		fastgltf::GltfFileStream stream(input);
		if (stream.isOpen())
			(void)parser.loadGltf(stream, scratch, options);
	}
	{
		auto mapped = fastgltf::MappedGltfFile::FromPath(input);
		if (mapped.error() == fastgltf::Error::None)
			(void)parser.loadGltf(mapped.get(), scratch, options);
	}
	std::error_code ec;
	fs::remove(input, ec);
	return 0;
}
