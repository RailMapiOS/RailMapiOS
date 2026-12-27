//
//  DeparturesFeature.swift
//  RailMapiOS
//
//  The trains that leave a station on a day.
//

import ComposableArchitecture
import Foundation

@Reducer
struct DeparturesFeature {
    @ObservableState
    struct State: Equatable {
        let station: TransitStation
        var day: Date
        var destination = ""
        var departures: [StationDeparture] = []
        var isLoading = false
        var hasFailed = false

        var shownDepartures: [StationDeparture] {
            departures.filter { $0.goes(to: destination) }
        }

        /// The first train still to leave, to open the list there.
        func nextDeparture(at now: Date) -> StationDeparture? {
            shownDepartures.first { $0.date >= now }
        }
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case onAppear
        case retryTapped
        case departuresReceived([StationDeparture])
        case departureTapped(StationDeparture)
        case trainReceived(VehicleJourney, StationDeparture)
        case failed
        case delegate(Delegate)

        @CasePathable
        enum Delegate {
            case trainPicked(VehicleJourney, StationDeparture)
        }
    }

    @Dependency(\.stationClient) var stationClient

    private enum CancelID { case load }

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .onAppear:
                // Also sent when coming back from a train.
                guard state.departures.isEmpty else { return .none }
                return load(&state)

            case .binding(\.day):
                state.departures = []
                return load(&state)

            case .retryTapped:
                return load(&state)

            case .departuresReceived(let departures):
                state.isLoading = false
                state.departures = departures
                return .none

            case .departureTapped(let departure):
                return .run { send in
                    await send(.trainReceived(try await stationClient.vehicleJourney(departure), departure))
                } catch: { _, send in
                    await send(.failed)
                }
                .cancellable(id: CancelID.load, cancelInFlight: true)

            case .trainReceived(let journey, let departure):
                return .send(.delegate(.trainPicked(journey, departure)))

            case .failed:
                state.isLoading = false
                state.hasFailed = true
                state.departures = []
                return .none

            case .binding, .delegate:
                return .none
            }
        }
    }

    private func load(_ state: inout State) -> Effect<Action> {
        state.isLoading = true
        state.hasFailed = false
        return .run { [station = state.station, day = state.day] send in
            await send(.departuresReceived(try await stationClient.departures(station, day)))
        } catch: { _, send in
            await send(.failed)
        }
        .cancellable(id: CancelID.load, cancelInFlight: true)
    }
}
