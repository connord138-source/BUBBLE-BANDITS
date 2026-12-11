--!strict
-- Server entry point: builds the world, then starts each service once, in order.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Services = script.Parent.Services
local World = script.Parent.World

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local GrayboxBuilder = require(World.GrayboxBuilder)
local DataService = require(Services.DataService)
local SyncService = require(Services.SyncService)
local PlotService = require(Services.PlotService)
local SpawnService = require(Services.SpawnService)
local CaptureService = require(Services.CaptureService)
local IncomeService = require(Services.IncomeService)
local UpgradeService = require(Services.UpgradeService)
local GuardBot = require(Services.GuardBot)
local RaidService = require(Services.RaidService)
local DuelService = require(Services.DuelService)

Remotes.init()
GrayboxBuilder.build()
DataService.start()
SyncService.start()
PlotService.start()
SpawnService.start()
CaptureService.start()
IncomeService.start()
UpgradeService.start()
GuardBot.start()
RaidService.start()
DuelService.start()
