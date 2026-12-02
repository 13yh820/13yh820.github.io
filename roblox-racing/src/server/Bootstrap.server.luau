--!strict
-- サーバーの入口。各サービスを起動する。

local CarService = require(script.Parent:WaitForChild("CarService"))
local RaceService = require(script.Parent:WaitForChild("RaceService"))

-- コールバックの登録(RaceService)を先に済ませてから、プレイヤーの車を出す
RaceService.Start()
CarService.Start()
