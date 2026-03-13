local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Signal egg shop to wait for terrain
local terrainReady = Instance.new("BindableEvent")
terrainReady.Name = "TerrainReady"
terrainReady.Parent = ReplicatedStorage

local terrain = workspace.Terrain
terrain:Clear()

-- ─────────────────────────────────────────────────────────────
-- CONFIGURATION
-- ─────────────────────────────────────────────────────────────
local MAP_SIZE   = 320   -- total map width/depth (studs)
local HALF       = MAP_SIZE / 2
local RESOLUTION = 4     -- studs per voxel
local BASE_Y     = -8    -- sea level

-- Egg shop clearing centre (keep it flat)
local CLEARING_X = 72
local CLEARING_Z = 0
local CLEARING_R = 22   -- radius of flat clearing

-- ─────────────────────────────────────────────────────────────
-- NOISE HELPERS
-- ─────────────────────────────────────────────────────────────
local function Noise(x, z, scale, seed)
	return math.noise(x / scale + seed, z / scale + seed)
end

local function HeightAt(x, z)
	-- Distance from egg shop clearing — flatten it
	local dx = x - CLEARING_X
	local dz = z - CLEARING_Z
	local distToClearing = math.sqrt(dx*dx + dz*dz)
	local clearBlend = math.clamp(1 - (distToClearing - CLEARING_R) / 18, 0, 1)

	-- Layered noise for natural terrain
	local h = 0
	h = h + Noise(x, z, 90, 1.7)   * 22   -- large rolling hills
	h = h + Noise(x, z, 38, 3.2)   * 10   -- medium bumps
	h = h + Noise(x, z, 14, 5.8)   * 4    -- small surface detail
	h = h + Noise(x, z, 6,  9.1)   * 1.2  -- fine micro-detail

	-- Stream valley: a winding channel running roughly Z-axis
	local streamX = math.sin(z * 0.018) * 28  -- winding offset
	local streamDist = math.abs(x - streamX)
	local streamDepth = math.max(0, 1 - streamDist / 12) * 9
	h = h - streamDepth

	-- Flatten the egg-machine clearing
	h = h * (1 - clearBlend) + (clearBlend * 0)

	return BASE_Y + h
end

-- ─────────────────────────────────────────────────────────────
-- MATERIAL SELECTION
-- ─────────────────────────────────────────────────────────────
local function GetMaterial(x, z, y, height)
	-- Below stream level = water
	if y < BASE_Y - 1 then return Enum.Material.Water end

	-- Waterline / muddy banks
	if y < BASE_Y + 1.5 then return Enum.Material.Sand end

	-- Mossy patches near edges and flat areas
	local mossNoise = Noise(x, z, 22, 11.3)
	if mossNoise > 0.15 then return Enum.Material.Moss end

	-- Rocky outcrops on steep/high ground
	if y > BASE_Y + 14 then return Enum.Material.Rock end

	-- Default forest floor
	return Enum.Material.Grass
end

-- ─────────────────────────────────────────────────────────────
-- FILL TERRAIN VOXELS
-- ─────────────────────────────────────────────────────────────
print("[BugCollector] Generating terrain...")

-- Grid-align Y bounds to RESOLUTION so WriteVoxels won't error
local Y_MIN = math.floor((BASE_Y - 30) / RESOLUTION) * RESOLUTION  -- -40
local Y_MAX = math.ceil((BASE_Y + 40) / RESOLUTION) * RESOLUTION   --  32

local region = Region3.new(
	Vector3.new(-HALF, Y_MIN, -HALF),
	Vector3.new( HALF, Y_MAX,  HALF)
)

local occupancy = {}
local materials = {}

local xSteps = MAP_SIZE / RESOLUTION                 -- 80
local ySteps = (Y_MAX - Y_MIN) / RESOLUTION         -- 18
local zSteps = MAP_SIZE / RESOLUTION                 -- 80

for xi = 1, xSteps do
	occupancy[xi] = {}; materials[xi] = {}
	for yi = 1, ySteps do
		occupancy[xi][yi] = {}; materials[xi][yi] = {}
		for zi = 1, zSteps do
			local wx = -HALF + (xi - 0.5) * RESOLUTION
			local wy = Y_MIN + (yi - 0.5) * RESOLUTION
			local wz = -HALF + (zi - 0.5) * RESOLUTION
			local surfY = HeightAt(wx, wz)
			local occ = 0
			local mat = Enum.Material.Grass

			if wy <= surfY then
				occ = math.clamp((surfY - wy) / RESOLUTION + 0.5, 0, 1)
				mat = GetMaterial(wx, wz, wy, surfY)
			elseif wy <= BASE_Y - 0.5 then
				-- Water fill below base
				occ = 1; mat = Enum.Material.Water
			end

			occupancy[xi][yi][zi] = occ
			materials[xi][yi][zi] = mat
		end
	end
end

terrain:WriteVoxels(region, RESOLUTION, materials, occupancy)
print("[BugCollector] Terrain voxels written.")

-- ─────────────────────────────────────────────────────────────
-- MUSHROOM PROPS (scattered decoration)
-- ─────────────────────────────────────────────────────────────
local MUSHROOM_COLORS = {
	Color3.fromRGB(200, 50,  40),   -- classic red
	Color3.fromRGB(220, 140, 30),   -- orange
	Color3.fromRGB(160, 60, 200),   -- purple
	Color3.fromRGB(60,  150, 200),  -- blue
	Color3.fromRGB(230, 220, 60),   -- yellow
}

local mushroomsFolder = Instance.new("Folder")
mushroomsFolder.Name = "Mushrooms"
mushroomsFolder.Parent = workspace

local function RaycastGround(x, z)
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = {mushroomsFolder}
	local result = workspace:Raycast(Vector3.new(x, 200, z), Vector3.new(0,-400,0), rp)
	return result and result.Position.Y or BASE_Y
end

local function BuildMushroom(x, z, scale)
	local gy = RaycastGround(x, z)
	if gy < BASE_Y then return end  -- don't place in water

	-- Keep out of clearing
	local dx, dz2 = x - CLEARING_X, z - CLEARING_Z
	if math.sqrt(dx*dx + dz2*dz2) < CLEARING_R + 8 then return end

	local capColor = MUSHROOM_COLORS[math.random(1, #MUSHROOM_COLORS)]
	local model = Instance.new("Model"); model.Name = "Mushroom"; model.Parent = mushroomsFolder

	-- Stem
	local stem = Instance.new("Part")
	stem.Shape = Enum.PartType.Cylinder
	stem.Size = Vector3.new(scale * 3, scale * 1.1, scale * 1.1)
	stem.CFrame = CFrame.new(x, gy + scale * 1.5, z) * CFrame.Angles(0, 0, math.pi/2)
	stem.BrickColor = BrickColor.new("White"); stem.Material = Enum.Material.SmoothPlastic
	stem.Anchored = true; stem.CanCollide = true; stem.CastShadow = false; stem.Parent = model

	-- Cap
	local cap = Instance.new("Part")
	cap.Shape = Enum.PartType.Ball
	cap.Size = Vector3.new(scale * 3.5, scale * 1.8, scale * 3.5)
	cap.Position = Vector3.new(x, gy + scale * 3.2, z)
	cap.Color = capColor; cap.Material = Enum.Material.SmoothPlastic
	cap.Anchored = true; cap.CanCollide = true; cap.CastShadow = false; cap.Parent = model

	-- Spots on cap (small white circles)
	for _ = 1, math.random(3, 6) do
		local spotAngle = math.random() * math.pi * 2
		local spotR = scale * 0.8 + math.random() * scale * 0.8
		local spot = Instance.new("Part")
		spot.Shape = Enum.PartType.Ball
		spot.Size = Vector3.new(scale * 0.35, scale * 0.18, scale * 0.35)
		spot.Position = Vector3.new(
			x + math.cos(spotAngle) * spotR,
			gy + scale * 3.5,
			z + math.sin(spotAngle) * spotR
		)
		spot.BrickColor = BrickColor.new("White"); spot.Material = Enum.Material.SmoothPlastic
		spot.Anchored = true; spot.CanCollide = false; spot.CastShadow = false; spot.Parent = model
	end

	-- Soft glow under cap
	local glow = Instance.new("PointLight")
	glow.Color = capColor; glow.Brightness = 0.6; glow.Range = scale * 6; glow.Parent = cap
end

-- Place mushrooms around the map
-- Use a local seeded generator so mushroom placement is deterministic
-- WITHOUT clobbering the global RNG used by bug spawners and mutation rolls
local function SeededRandom(seed)
	local s = seed
	return function(min, max)
		s = (s * 1664525 + 1013904223) % (2^32)
		local r = s / (2^32)
		if min and max then return math.floor(r * (max - min + 1)) + min end
		return r
	end
end
local srand = SeededRandom(42)

local MUSHROOM_COUNT = 120
for _ = 1, MUSHROOM_COUNT do
	local x = srand(-HALF + 10, HALF - 10)
	local z = srand(-HALF + 10, HALF - 10)
	local scale = 0.6 + srand() * 2.2
	BuildMushroom(x, z, scale)
end

-- ── Extra-large feature mushrooms scattered for atmosphere ────
for _ = 1, 12 do
	local x = srand(-HALF + 20, HALF - 20)
	local z = srand(-HALF + 20, HALF - 20)
	BuildMushroom(x, z, 3.5 + srand() * 2)
end

-- ─────────────────────────────────────────────────────────────
-- AMBIENT LIGHTING
-- ─────────────────────────────────────────────────────────────
local lighting = game:GetService("Lighting")
lighting.Ambient              = Color3.fromRGB(60, 50, 100)      -- cool purple night ambient
lighting.Brightness           = 1.2
lighting.OutdoorAmbient       = Color3.fromRGB(70, 90, 60)       -- green-tinted outdoor
lighting.FogColor             = Color3.fromRGB(30, 25, 60)
lighting.FogStart             = 80
lighting.FogEnd               = 260
lighting.ClockTime            = 21.5  -- dusk / moonlit

-- Atmospheric bloom
local bloom = Instance.new("BloomEffect")
bloom.Intensity = 0.3; bloom.Size = 20; bloom.Threshold = 0.95
bloom.Parent = lighting

-- Colour correction for fantasy feel
local cc = Instance.new("ColorCorrectionEffect")
cc.Saturation = 0.2; cc.Contrast = 0.08; cc.Brightness = -0.04
cc.TintColor = Color3.fromRGB(210, 200, 255)
cc.Parent = lighting

print("[BugCollector] Mushrooms placed. Terrain ready.")
task.wait(1)
terrainReady:Fire()
