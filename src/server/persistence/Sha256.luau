--!strict

local band, bxor, bnot, rshift, rotate = bit32.band, bit32.bxor, bit32.bnot, bit32.rshift, bit32.rrotate
local K = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}
local WORD = 4294967296

-- FIPS 180-4 SHA-256, shared by standalone tests and the Roblox server.
return function(message: string): string
	local bits = #message * 8
	local padded = message .. "\128" .. string.rep("\0", (55 - #message) % 64)
		.. string.pack(">I4I4", math.floor(bits / WORD), bits % WORD)
	local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
	local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
	local words: { number } = table.create(64, 0)
	for offset = 1, #padded, 64 do
		for i = 1, 16 do
			local word = string.unpack(">I4", padded, offset + (i - 1) * 4)
			words[i] = word :: number
		end
		for i = 17, 64 do
			local x, y = words[i - 15], words[i - 2]
			local s0 = bxor(rotate(x, 7), rotate(x, 18), rshift(x, 3))
			local s1 = bxor(rotate(y, 17), rotate(y, 19), rshift(y, 10))
			words[i] = (words[i - 16] + s0 + words[i - 7] + s1) % WORD
		end
		local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
		for i = 1, 64 do
			local s1 = bxor(rotate(e, 6), rotate(e, 11), rotate(e, 25))
			local choose = bxor(band(e, f), band(bnot(e), g))
			local t1 = (h + s1 + choose + K[i] + words[i]) % WORD
			local s0 = bxor(rotate(a, 2), rotate(a, 13), rotate(a, 22))
			local majority = bxor(band(a, b), band(a, c), band(b, c))
			a, b, c, d, e, f, g, h = (t1 + s0 + majority) % WORD, a, b, c, (d + t1) % WORD, e, f, g
		end
		h0, h1, h2, h3 = (h0 + a) % WORD, (h1 + b) % WORD, (h2 + c) % WORD, (h3 + d) % WORD
		h4, h5, h6, h7 = (h4 + e) % WORD, (h5 + f) % WORD, (h6 + g) % WORD, (h7 + h) % WORD
	end
	return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end
