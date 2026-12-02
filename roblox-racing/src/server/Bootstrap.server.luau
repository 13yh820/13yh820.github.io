--!strict
-- サーバーの入口。各サービスを起動する。

local DataService = require(script.Parent:WaitForChild("DataService"))
local CarService = require(script.Parent:WaitForChild("CarService"))
local MonetizationService = require(script.Parent:WaitForChild("MonetizationService"))
local RaceService = require(script.Parent:WaitForChild("RaceService"))
local GarageService = require(script.Parent:WaitForChild("GarageService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))

-- データの読み込み → リモートとコールバックの登録 → プレイヤーの車を出す、の順
DataService.Start()
MonetizationService.Start()
RaceService.Start()
GarageService.Start()
LeaderboardService.Start()
CarService.Start()
