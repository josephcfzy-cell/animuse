import Foundation

enum ActionCycleEdit {
    enum Edit {
        case set(id:UUID,mode:ActionInstance.CycleMode,rate:Double,phase:Double,reverse:Bool)
        case clear(id:UUID)
    }
    @discardableResult static func apply(_ edit:Edit,in p:inout Project)throws -> UUID {
        let id:UUID
        switch edit { case let .set(key,_,_,_,_),let .clear(key):id=key }
        guard let i=p.actionInstanceList.firstIndex(where:{ $0.id==id }) else {throw ActionInstanceError.missing}
        let next:ActionInstance.Cycle?
        switch edit {
        case let .set(_,mode,rate,phase,reverse):
            let item=ActionInstance.Cycle(mode:mode,rate:rate,phase:phase,reverse:reverse)
            guard item.valid else {throw ActionInstanceError.invalidRange}
            next=item
        case .clear:next=nil
        }
        p.actionInstances?[i].cycle=next
        return id
    }
}
