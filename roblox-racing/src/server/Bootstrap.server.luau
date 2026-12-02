--!strict
-- サーバーの入口。各サービスを起動する。

local DataService = require(script.Parent:WaitForChild("DataService"))
local CarService = require(script.Parent:WaitForChild("CarService"))
local RaceService = require(script.Parent:WaitForChild("RaceService"))
local GarageService = require(script.Parent:WaitForChild("GarageService"))

-- データの読み込み → リモートとコールバックの登録 → プレイヤーの車を出す、の順
DataService.Start()
RaceService.Start()
GarageService.Start()
CarService.Start()
