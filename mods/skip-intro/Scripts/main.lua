local widgets = {
    {
        class = "/Game/UI/SplashScreens/WBP_CompanySplash.WBP_CompanySplash_C",
    },
    {
        class = "/Game/UI/SplashScreens/WBP_EpilepsyWarning.WBP_EpilepsyWarning_C",
        enableSkip = true,
    },
    {
        class = "/Game/UI/SplashScreens/WBP_IntroLoreSplash.WBP_IntroLoreSplash_C",
    },
}

for _, target in ipairs(widgets) do
    NotifyOnNewObject(target.class, function(widget)
        if widget:HasAnyFlags(EObjectFlags.RF_ClassDefaultObject) then
            return false
        end

        ExecuteInGameThread(function()
            if not widget:IsValid() then
                return
            end
            if target.enableSkip then
                widget.CanKill = true
            end
            widget:kill()
        end)
        return true
    end)
end

print("[LimakuuSkipIntro] Startup sequence skip enabled\n")
