--!strict

type Bucket = {
	Tokens: number,
	LastUpdated: number,
}

type PlayerBuckets = { [string]: Bucket }

local bucketsByUserId: { [number]: PlayerBuckets } = {}
local violationCountsByUserId: { [number]: number } = {}

local function stepBucket(bucket: Bucket, now: number, burst: number, perSecond: number): boolean
	local elapsed = math.max(0, now - bucket.LastUpdated)
	bucket.Tokens = math.min(burst, bucket.Tokens + (elapsed * perSecond))
	bucket.LastUpdated = now

	if bucket.Tokens < 1 then
		return false
	end

	bucket.Tokens -= 1
	return true
end

local function allow(player: Player, actionKey: string, burst: number, perSecond: number): boolean
	local userId = player.UserId
	local now = os.clock()

	local playerBuckets = bucketsByUserId[userId]
	if not playerBuckets then
		playerBuckets = {}
		bucketsByUserId[userId] = playerBuckets
	end

	local bucket = playerBuckets[actionKey]
	if not bucket then
		bucket = {
			Tokens = burst,
			LastUpdated = now,
		}
		playerBuckets[actionKey] = bucket
	end

	local ok = stepBucket(bucket, now, burst, perSecond)
	if not ok then
		violationCountsByUserId[userId] = (violationCountsByUserId[userId] or 0) + 1
	end
	return ok
end

local function recordViolation(player: Player): ()
	local userId = player.UserId
	violationCountsByUserId[userId] = (violationCountsByUserId[userId] or 0) + 1
end

local function getViolationCount(player: Player): number
	return violationCountsByUserId[player.UserId] or 0
end

local function clearPlayer(player: Player): ()
	local userId = player.UserId
	bucketsByUserId[userId] = nil
	violationCountsByUserId[userId] = nil
end

local RateLimiter = table.freeze({
	Allow = allow,
	RecordViolation = recordViolation,
	GetViolationCount = getViolationCount,
	ClearPlayer = clearPlayer,
})

return RateLimiter
