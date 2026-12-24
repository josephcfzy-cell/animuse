import Foundation

struct CloudServiceProfile: Codable, Identifiable {
    static let legacy = "legacy"
    static let storeKey = "cloud.services"
    static let selectionKey = "cloud.activeService"

    var id: String
    var name: String
    var provider: CloudProvider
    var address: String
    var model = ""
    var models: [String] = []
    var modelInfo: [String:CloudWire.ModelInfo] = [:]
    var modelLimits: [String:Int] = [:]
    var reasoning = CloudReasoning.standard
    var scope = UUID()

    var credentialKey: String { id == Self.legacy ? "cloud.apiKey" : "cloud.service.\(id).apiKey" }

    static func read(_ defaults: UserDefaults) -> [Self] {
        if let data = defaults.data(forKey:storeKey), let profiles = try? JSONDecoder().decode([Self].self,from:data),
           !profiles.isEmpty { return profiles }
        let address = defaults.string(forKey:"cloud.baseURL") ?? "https://open.bigmodel.cn/api/coding/paas/v4"
        let provider = CloudProvider(rawValue:defaults.string(forKey:"cloud.provider") ?? "") ?? .auto
        let host = URLComponents(string:address)?.host ?? "原有服务"
        return [.init(id:legacy,name:host == "open.bigmodel.cn" ? "智谱 GLM" : host,provider:provider,address:address,
                      model:defaults.string(forKey:"cloud.model") ?? "glm-5.3-flash",
                      models:defaults.stringArray(forKey:"cloud.models") ?? [],
                      scope:defaults.string(forKey:"chat.cloud.scope").flatMap(UUID.init(uuidString:)) ?? UUID())]
    }
}

extension AppModel {
    static let cloudServicesDidChange = Notification.Name("Animuse.CloudServicesDidChange")

    var canChangeCloudService: Bool { !chatBusy && !isPlanning && !filmAgent.isRunning }

    var cloudModelChoices: [String] {
        let saved = cloudModel.trimmingCharacters(in:.whitespacesAndNewlines)
        let models = CloudWire.conversationModels(detectedModels)
        return saved.isEmpty || models.contains(saved) ? models : [saved] + models
    }

    func cloudGeneration(for model:String) -> CloudWire.Generation {
        .init(reasoning:cloudReasoning,modelInfo:cloudModelInfo[model],requiredMaxTokens:cloudModelLimits[model])
    }

    func selectCloudModel(_ model:String) {
        guard canChangeCloudService, cloudModel != model else { return }
        cloudModel = model
        cloudStatus = ""
        savePlannerSettings()
    }

    func selectCloudReasoning(_ reasoning:CloudReasoning) {
        guard canChangeCloudService, cloudReasoning != reasoning else { return }
        cloudReasoning = reasoning
        savePlannerSettings()
    }

    func selectCloudService(_ id:String) {
        guard canChangeCloudService else { return }
        let profiles = CloudServiceProfile.read(.standard)
        guard let profile = profiles.first(where:{ $0.id == id }) else { return }
        if profile.id != activeCloudServiceID { loadCloudService(profile,profiles:profiles) }
        plannerKind = .cloud
        savePlannerSettings()
    }

    @discardableResult
    func addCloudService(name:String, address:String, provider:CloudProvider, model:String, key:String) -> Bool {
        guard canChangeCloudService else { return false }
        let cleanName = name.trimmingCharacters(in:.whitespacesAndNewlines)
        let cleanAddress = address.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !cleanName.isEmpty, CloudWire.chatURL(provider:provider,baseURL:cleanAddress) != nil else { return false }
        var new = CloudServiceProfile(id:UUID().uuidString,name:cleanName,provider:provider,address:cleanAddress,
                                      model:model.trimmingCharacters(in:.whitespacesAndNewlines))
        if CloudWire.GLM54Messages.matches(provider,cleanAddress,new.model) {
            new.modelLimits[new.model]=CloudWire.GLM54Messages.outputBudget
        }
        let credential = key.trimmingCharacters(in:.whitespacesAndNewlines)
        guard credential.isEmpty || Keychain.save(key:new.credentialKey,value:credential) else { return false }
        var profiles = CloudServiceProfile.read(.standard)
        profiles.append(new)
        storeCloudServices(profiles)
        loadCloudService(new,profiles:profiles)
        plannerKind = .cloud
        savePlannerSettings()
        return true
    }

    func renameCloudService(_ name:String) {
        let title = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard canChangeCloudService, !title.isEmpty,
              let index = cloudServices.firstIndex(where:{ $0.id == activeCloudServiceID }) else { return }
        cloudServices[index].name = title
        savePlannerSettings()
    }

    func removeCloudService(_ id:String) {
        var profiles = CloudServiceProfile.read(.standard)
        guard canChangeCloudService, profiles.count > 1,
              let profile = profiles.first(where:{ $0.id == id }) else { return }
        guard Keychain.save(key:profile.credentialKey,value:"") else {
            showToast("钥匙串更新失败，请解锁设备后重试。",error:true)
            return
        }
        profiles.removeAll { $0.id == id }
        storeCloudServices(profiles)
        if activeCloudServiceID == id {
            loadCloudService(profiles[0],profiles:profiles)
            savePlannerSettings()
        } else { cloudServices = profiles }
    }

    private func loadCloudService(_ profile: CloudServiceProfile, profiles: [CloudServiceProfile]) {
        cloudServices = profiles
        activeCloudServiceID = profile.id
        cloudAPIKey = Keychain.load(key:profile.credentialKey) ?? ""
        cloudProvider = profile.provider
        cloudBaseURL = profile.address
        cloudModel = profile.model
        cloudModelLimits = profile.modelLimits
        cloudReasoning = profile.reasoning
        detectedModels = profile.models
        cloudModelInfo = profile.modelInfo
        cloudStatus = ""
        resolvedCloudModel = ""
        invalidateCloudConfiguration()
        chatCloudScope = profile.scope
    }

    private func storeCloudServices(_ profiles:[CloudServiceProfile]) {
        let data = try? JSONEncoder().encode(profiles)
        if let data {
            UserDefaults.standard.set(data,forKey:CloudServiceProfile.storeKey)
            NotificationCenter.default.post(name:Self.cloudServicesDidChange,object:self)
        }
    }

    func refreshCloudServices() {
        let profiles = CloudServiceProfile.read(.standard)
        guard let active = profiles.first(where:{ $0.id == activeCloudServiceID }) else {
            loadCloudService(profiles[0],profiles:profiles)
            return
        }
        if (Keychain.load(key:active.credentialKey) ?? "") != cloudAPIKey {
            loadCloudService(active,profiles:profiles)
        } else {
            cloudServices = profiles
        }
    }

    func savePlannerSettings(credentialChanged: Bool = false) {
        let defaults = UserDefaults.standard
        defaults.set(plannerKind.rawValue,forKey:"planner.kind")
        var profiles = CloudServiceProfile.read(defaults)
        guard let index = profiles.firstIndex(where:{ $0.id == activeCloudServiceID }) else { return }
        let key = profiles[index].credentialKey
        if credentialChanged, !Keychain.save(key:key,value:cloudAPIKey) {
            cloudAPIKey = Keychain.load(key:key) ?? ""
            cloudStatus = "钥匙串更新失败，已保留原密钥。请解锁设备后重试。"
            showToast(cloudStatus,error:true)
            return
        }
        // Changing another setting in an older window cannot overwrite a
        // credential or bind its history to a different account.
        if (Keychain.load(key:key) ?? "") == cloudAPIKey {
            profiles[index].scope = chatCloudScope
            profiles[index].models = detectedModels
            profiles[index].modelInfo = cloudModelInfo
        }
        profiles[index].name = cloudServices.first(where:{ $0.id == activeCloudServiceID })?.name ?? profiles[index].name
        profiles[index].provider = cloudProvider
        profiles[index].address = cloudBaseURL
        profiles[index].model = cloudModel
        profiles[index].reasoning = cloudReasoning
        profiles[index].modelLimits = cloudModelLimits
        storeCloudServices(profiles)
        cloudServices = profiles
        defaults.set(activeCloudServiceID,forKey:CloudServiceProfile.selectionKey)
    }
}
