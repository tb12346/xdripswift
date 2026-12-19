//
//  TreatmentsViewController.swift
//  xdrip
//
//  Created by Eduardo Pietre on 23/12/21.
//  Copyright © 2021 Johan Degraeve. All rights reserved.
//

import Foundation
import UIKit
import SwiftUI

class TreatmentsViewController: UIViewController {
    private enum TimelineItem {
        case treatment(TreatmentEntry)
        case context(AttentionContextEvent)

        var date: Date {
            switch self {
            case .treatment(let treatment): return treatment.date
            case .context(let event): return event.occurredAt
            }
        }
    }

    // MARK: - private properties
	
    /// TreatmentCollection is used to get and sort data.
    private var treatmentCollection: TreatmentCollection?

    /// Local food-context records are shown in the same dated timeline, but
    /// never become Core Data carbohydrate treatments.
    private var timelineDates: [DateOnly] = []
    private var timelineItemsByDate: [DateOnly: [TimelineItem]] = [:]
	
    /// reference to coreDataManager
    private var coreDataManager: CoreDataManager!
	
    /// reference to treatmentEntryAccessor
    private var treatmentEntryAccessor: TreatmentEntryAccessor!
    
    /// keep track of whether the observers were already added/registered (to make sure before we try to remove them)
    private var didAddObservers: Bool = false
	
    // Outlets
    @IBOutlet weak var titleNavigation: UINavigationItem!
    
    @IBOutlet weak var tableView: UITableView!
    
    @IBOutlet weak var filterLabelOutlet: UILabel!
    
    @IBOutlet weak var filterSmallBolusButtonOutlet: UIButton!
    @IBOutlet weak var filterBolusButtonOutlet: UIButton!
    @IBOutlet weak var filterCarbsButtonOutlet: UIButton!
    @IBOutlet weak var filterBasalButtonOutlet: UIButton!

    #if DEBUG
    private var attentionEngineDebugButton: UIBarButtonItem?
    #endif
    
    // Actions
    @IBAction func filterSmallBolusButtonAction(_ sender: UIButton) {
        // invert the value. Changing this UserDefault will also trigger the observer to update the table
        UserDefaults.standard.showSmallBolusTreatmentsInList.toggle()
        
        // set the button state
        filterSmallBolusButtonOutlet.isSelected = UserDefaults.standard.showSmallBolusTreatmentsInList
    }
    
    @IBAction func filterBolusButtonAction(_ sender: UIButton) {
        // invert the value. Changing this UserDefault will also trigger the observer to update the table
        UserDefaults.standard.showBolusTreatmentsInList.toggle()
        
        // set the button state
        filterBolusButtonOutlet.isSelected = UserDefaults.standard.showBolusTreatmentsInList
        
        // if the user chooses to hide all boluses, then also disable the showSmallBolus button as it is irrelavant
        if !UserDefaults.standard.showBolusTreatmentsInList {
            filterSmallBolusButtonOutlet.disable()
            
        } else {
            // if not, then enable it
            filterSmallBolusButtonOutlet.enable()
        }
    }
    
    @IBAction func filterCarbsButtonAction(_ sender: UIButton) {
        // invert the value. Changing this UserDefault will also trigger the observer to update the table
        UserDefaults.standard.showCarbsTreatmentsInList.toggle()
        
        // set the button state
        filterCarbsButtonOutlet.isSelected = UserDefaults.standard.showCarbsTreatmentsInList
    }
    
    @IBAction func filterBasalButtonAction(_ sender: UIButton) {
        // invert the value. Changing this UserDefault will also trigger the observer to update the table
        UserDefaults.standard.showBasalTreatmentsInList.toggle()
        
        // set the button state
        filterBasalButtonOutlet.isSelected = UserDefaults.standard.showBasalTreatmentsInList
    }
    
    // MARK: - View Life Cycle
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
		
        // Fixes dark mode issues
        if let navigationBar = navigationController?.navigationBar {
            navigationBar.barStyle = UIBarStyle.black
            navigationBar.isTranslucent = true
            navigationBar.barTintColor = UIColor.black
            navigationBar.titleTextAttributes = [NSAttributedString.Key.foregroundColor: UIColor.white]
        }
        
        filterBasalButtonOutlet.isHidden = UserDefaults.standard.nightscoutFollowType == .none
        
        // set the initial filter button states as per the values in UserDefaults
        filterSmallBolusButtonOutlet.isSelected = UserDefaults.standard.showSmallBolusTreatmentsInList
        filterBolusButtonOutlet.isSelected = UserDefaults.standard.showBolusTreatmentsInList
        filterCarbsButtonOutlet.isSelected = UserDefaults.standard.showCarbsTreatmentsInList
        filterBasalButtonOutlet.isSelected = UserDefaults.standard.showBasalTreatmentsInList
        
        // set up the button configuration to show the correct image (per state), text (i.e. nothing!) and size. The empty title is just a fix to prevent the default label being shown at runtime (it's doesn't happen in UIBuilder)
        filterBolusButtonOutlet.setImage(UIImage(systemName: "arrowtriangle.down"), for: .normal)
        filterBolusButtonOutlet.setImage(UIImage(systemName: "arrowtriangle.down.fill"), for: .selected)
        filterBolusButtonOutlet.setTitle("", for: .normal)
        
        filterSmallBolusButtonOutlet.setImage(UIImage(systemName: "arrowtriangle.down"), for: .normal)
        filterSmallBolusButtonOutlet.setImage(UIImage(systemName: "arrowtriangle.down"), for: .disabled)
        filterSmallBolusButtonOutlet.setImage(UIImage(systemName: "arrowtriangle.down.fill"), for: .selected)
        filterSmallBolusButtonOutlet.setTitle("", for: .normal)
        
        // let's also scale down the micro-bolus button image as even though it is initially set in UIBuilder, once we manipulate the image to show it filled, or not, then we lose the symbol scale attribute.
        filterSmallBolusButtonOutlet.imageView?.layer.transform = CATransform3DMakeScale(0.6, 0.6, 0.6)
        
        filterCarbsButtonOutlet.setImage(UIImage(systemName: "circle"), for: .normal)
        filterCarbsButtonOutlet.setImage(UIImage(systemName: "circle.fill"), for: .selected)
        filterCarbsButtonOutlet.setTitle("", for: .normal)
        
        filterBasalButtonOutlet.setImage(UIImage(systemName: "chart.bar"), for: .normal)
        filterBasalButtonOutlet.setImage(UIImage(systemName: "chart.bar.fill"), for: .selected)
        filterBasalButtonOutlet.setTitle("", for: .normal)
        
        filterLabelOutlet.text = Texts_TreatmentsView.filterTreatmentsLabel
        
        titleNavigation.title = Texts_TreatmentsView.treatmentsTitle

        #if DEBUG
        installAttentionEngineDebugActionIfNeeded()
        #endif
        
        UserDefaults.standard.addObserver(self, forKeyPath: UserDefaults.Key.nightscoutTreatmentsUpdateCounter.rawValue, options: .new, context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: UserDefaults.Key.bloodGlucoseUnitIsMgDl.rawValue, options: .new, context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: UserDefaults.Key.smallBolusTreatmentThreshold.rawValue, options: .new, context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: UserDefaults.Key.showSmallBolusTreatmentsInList.rawValue, options: .new, context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: UserDefaults.Key.showBolusTreatmentsInList.rawValue, options: .new, context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: UserDefaults.Key.showCarbsTreatmentsInList.rawValue, options: .new, context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: UserDefaults.Key.showBasalTreatmentsInList.rawValue, options: .new, context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: UserDefaults.Key.nightscoutFollowType.rawValue, options: .new, context: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(attentionContextDidChange), name: .attentionContextDidChange, object: nil)

        if treatmentEntryAccessor != nil {
            reload()
        }
    }

    @objc private func attentionContextDidChange() {
        guard isViewLoaded, treatmentEntryAccessor != nil else { return }
        reload()
    }
	
    /// Override prepare for segue, we must call configure on the TreatmentsInsertViewController.
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        // Check if is the segueIdentifier to TreatmentsInsert.
        guard let segueIndentifier = segue.identifier, segueIndentifier == TreatmentsViewController.SegueIdentifiers.TreatmentsToNewTreatmentsSegue.rawValue else {
            return
        }
		
        // Cast the destination to TreatmentsInsertViewController (if possible).
        // And assures the destination and coreData are valid.
        guard let insertViewController = segue.destination as? TreatmentsInsertViewController else {
            fatalError("In TreatmentsInsertViewController, prepare for segue, viewcontroller is not TreatmentsInsertViewController")
        }

        // Configure insertViewController with CoreData instance and complete handler.
        insertViewController.configure(treatMentEntryToUpdate: sender as? TreatmentEntry, coreDataManager: coreDataManager, completionHandler: {
            self.reload()
        })
    }

    override func shouldPerformSegue(withIdentifier identifier: String, sender: Any?) -> Bool {
        guard identifier == TreatmentsViewController.SegueIdentifiers.TreatmentsToNewTreatmentsSegue.rawValue,
              sender is UIBarButtonItem else {
            return true
        }

        presentUnifiedEntry()
        return false
    }
	
    // MARK: - public functions
	
    /// Configure will be called before this view is presented for the user.
    public func configure(coreDataManager: CoreDataManager) {
        // initalize private properties
        self.coreDataManager = coreDataManager
        treatmentEntryAccessor = TreatmentEntryAccessor(coreDataManager: coreDataManager)
	
        if isViewLoaded {
            reload()
        }
    }
	
    // MARK: - private functions
	
    /// Reloads treatmentCollection and calls reloadData on tableView.
    private func reload() {
        // set an array to hold the latest 7 days worth of treatments. Filter out any deleted treatments.
        var treatmentsArray = treatmentEntryAccessor.getLatestTreatments(howOld: TimeInterval(days: 7)).filter { !$0.treatmentdeleted }
        
        // filter out boluses if required
        if !UserDefaults.standard.showBolusTreatmentsInList {
            treatmentsArray = treatmentsArray.filter { ($0.treatmentType != .Insulin) || ($0.treatmentType != .Insulin && $0.value >= UserDefaults.standard.smallBolusTreatmentThreshold) }
            
        } else if !UserDefaults.standard.showSmallBolusTreatmentsInList {
            // as the user wants to show boluses, let's check if they also want to just filter out micro-boluses
            treatmentsArray = treatmentsArray.filter { ($0.treatmentType != .Insulin) || ($0.treatmentType == .Insulin && $0.value >= UserDefaults.standard.smallBolusTreatmentThreshold) }
        }
        
        // filter out carbs if required
        if !UserDefaults.standard.showCarbsTreatmentsInList {
            treatmentsArray = treatmentsArray.filter { $0.treatmentType != .Carbs }
        }
        
        // filter out Basal rates if required
        if !UserDefaults.standard.showBasalTreatmentsInList {
            treatmentsArray = treatmentsArray.filter { $0.treatmentType != .Basal }
        }
        
        // filter out BG Checks if required
        if !UserDefaults.standard.showBgCheckTreatmentsInList {
            treatmentsArray = treatmentsArray.filter { $0.treatmentType != .BgCheck }
        }

        // Keep the existing treatment collection for its canonical treatment
        // sorting, then merge local food context only for display.
        treatmentCollection = TreatmentCollection(treatments: treatmentsArray)

        var itemsByDate: [DateOnly: [TimelineItem]] = [:]
        for treatment in treatmentsArray {
            itemsByDate[DateOnly(date: treatment.date), default: []].append(.treatment(treatment))
        }

        let sevenDaysAgo = Date().addingTimeInterval(-TimeInterval(days: 7))
        for event in AttentionContextService.shared.activeEvents(since: sevenDaysAgo) {
            itemsByDate[DateOnly(date: event.occurredAt), default: []].append(.context(event))
        }

        timelineItemsByDate = itemsByDate
        timelineDates = Array(itemsByDate.keys).sorted(by: >)
        for date in timelineDates {
            timelineItemsByDate[date]?.sort { $0.date > $1.date }
        }
        
        tableView.reloadData()
    }

    func presentUnifiedEntry() {
        present(makeUnifiedEntryViewController(), animated: true)
    }

    func makeUnifiedEntryViewController() -> UIViewController {
        let viewController = UIHostingController(rootView: UnifiedTreatmentEntryView(
            onLog: { [weak self] draft in self?.logUnifiedEntry(draft) },
            onCancel: {}
        ))
        viewController.overrideUserInterfaceStyle = .dark
        return viewController
    }

    #if DEBUG
    /// V7 developer entry point: the engine inspects the same local context
    /// timeline shown by Treatments, but remains entirely shadow-only.
    private func installAttentionEngineDebugActionIfNeeded() {
        guard attentionEngineDebugButton == nil else { return }
        let button = UIBarButtonItem(
            image: UIImage(systemName: "waveform.path.ecg"),
            style: .plain,
            target: self,
            action: #selector(openAttentionEngineDebug)
        )
        button.accessibilityLabel = "Attention Engine debug"

        var items = titleNavigation.rightBarButtonItems ?? []
        if items.isEmpty, let existing = titleNavigation.rightBarButtonItem {
            items = [existing]
        }
        items.insert(button, at: 0)
        titleNavigation.rightBarButtonItems = items
        attentionEngineDebugButton = button
    }

    @objc private func openAttentionEngineDebug() {
        let dataSource = coreDataManager.map(AttentionEngineObservationDataSource.init)
        let viewController = UIHostingController(rootView: AttentionEngineDebugView(dataSource: dataSource))
        viewController.overrideUserInterfaceStyle = .dark
        present(viewController, animated: true)
    }
    #endif

    private func logUnifiedEntry(_ draft: UnifiedTreatmentDraft) {
        if draft.ate {
            if let event = AttentionContextService.shared.recordAte(now: draft.foodTime) {
                AttentionContextService.shared.updateAte(id: event.id, occurredAt: draft.foodTime, mealSize: draft.mealSize, note: draft.foodNote)
            }
        }

        if draft.exerciseEnabled {
            if draft.exerciseWhen == "Done", let activeExercise = AttentionContextService.shared.activeExercise() {
                AttentionContextService.shared.endExercise(id: activeExercise.id, type: draft.exerciseType)
            } else {
                _ = AttentionContextService.shared.recordExercise(
                    start: draft.exerciseStart,
                    end: draft.exerciseWhen == "Done" ? draft.exerciseEnd : nil,
                    type: draft.exerciseType
                )
            }
        }

        var dateOffset = TimeInterval(0)
        func logTreatment(_ value: Double?, type: TreatmentType) {
            guard let value else { return }
            _ = TreatmentEntry(
                date: Date(timeInterval: dateOffset, since: draft.insulinTime),
                value: value,
                treatmentType: type,
                nightscoutEventType: nil,
                enteredBy: nil,
                nsManagedObjectContext: coreDataManager.mainManagedObjectContext
            )
            dateOffset += 0.001
        }

        logTreatment(draft.fastInsulin, type: .Insulin)
        if let fastInsulin = draft.fastInsulin {
            UserDefaults.standard.recordFastInsulinProductDose(amount: fastInsulin, at: draft.insulinTime)
        }
        logTreatment(draft.longInsulin, type: .LongActingInsulin)
        if let bgCheck = draft.bgCheck {
            let converted = bgCheck.mmolToMgdl(mgDl: UserDefaults.standard.bloodGlucoseUnitIsMgDl).bgValueRounded(mgDl: UserDefaults.standard.bloodGlucoseUnitIsMgDl)
            logTreatment(converted, type: .BgCheck)
        }

        if draft.fastInsulin != nil || draft.longInsulin != nil || draft.bgCheck != nil {
            coreDataManager.saveChanges()
            if (UserDefaults.standard.timeStampLatestNightscoutSyncRequest ?? Date.distantPast).timeIntervalSinceNow < -ConstantsNightscout.minimiumTimeBetweenTwoTreatmentSyncsInSeconds {
                UserDefaults.standard.timeStampLatestNightscoutSyncRequest = .now
                UserDefaults.standard.nightscoutSyncRequired = true
            }
        }

        // Home presents this form directly. In that route the Treatments
        // controller can exist without its storyboard table being loaded;
        // reloading the nil outlet would crash immediately after a log.
        // When the user later opens Treatments, its normal appearance reload
        // picks up the saved records.
        if isViewLoaded {
            reload()
        }
    }
    
    // MARK: - overriden functions

    /// when one of the observed settings get changed, possible actions to take
    override public func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        if let keyPath = keyPath {
            if let keyPathEnum = UserDefaults.Key(rawValue: keyPath) {
                switch keyPathEnum {
                case UserDefaults.Key.nightscoutTreatmentsUpdateCounter, UserDefaults.Key.bloodGlucoseUnitIsMgDl, UserDefaults.Key.smallBolusTreatmentThreshold, UserDefaults.Key.showSmallBolusTreatmentsInList, UserDefaults.Key.showBolusTreatmentsInList, UserDefaults.Key.showCarbsTreatmentsInList, UserDefaults.Key.showBasalTreatmentsInList:
                    // Reloads data and table.
                    reload()
                    
                case UserDefaults.Key.nightscoutFollowType:
                    filterBasalButtonOutlet.isHidden = UserDefaults.standard.nightscoutFollowType == .none
                    
                default:
                    break
                }
            }
        }
    }
}

/// defines perform segue identifiers used within TreatmentsViewController
extension TreatmentsViewController {
    public enum SegueIdentifiers: String {
        /// to go from TreatmentsViewController to TreatmentsInsertViewController
        case TreatmentsToNewTreatmentsSegue
    }
}

// MARK: - conform to UITableViewDelegate and UITableViewDataSource

extension TreatmentsViewController: UITableViewDelegate, UITableViewDataSource {
    func numberOfSections(in tableView: UITableView) -> Int {
        return timelineDates.count
    }
	
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard section < timelineDates.count else { return 0 }
        return timelineItemsByDate[timelineDates[section]]?.count ?? 0
    }
	
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "TreatmentsCell", for: indexPath) as? TreatmentTableViewCell,
              let item = timelineItemsByDate[timelineDates[indexPath.section]]?[indexPath.row] else {
            fatalError("Unexpected Table View Cell")
        }

        switch item {
        case .context(let event):
            if event.kind == .ate {
                cell.setupWithAte(event)
            } else {
                cell.setupWithExercise(event)
            }
            cell.accessoryType = .disclosureIndicator
            cell.accessoryView = DTCustomColoredAccessory(color: ConstantsUI.disclosureIndicatorColor)
        case .treatment(let treatment):
            cell.setupWithTreatment(treatment)

            // Clicking a treatment opens the existing edit screen.
            switch treatment.treatmentType {
            case .Basal, .SiteChange, .SensorStart, .PumpBatteryChange:
                cell.accessoryType = .disclosureIndicator
                cell.accessoryView = nil
            default:
                cell.accessoryType = .disclosureIndicator
                cell.accessoryView = DTCustomColoredAccessory(color: ConstantsUI.disclosureIndicatorColor)
            }
        }
        
        return cell
    }
	
    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return true
    }
	
    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            guard let item = timelineItemsByDate[timelineDates[indexPath.section]]?[indexPath.row] else { return }

            switch item {
            case .context(let event):
                AttentionContextService.shared.undo(id: event.id)
            case .treatment(let treatment):
                treatment.treatmentdeleted = true
                treatment.uploaded = false
                coreDataManager.saveChanges()

                if (UserDefaults.standard.timeStampLatestNightscoutSyncRequest ?? Date.distantPast).timeIntervalSinceNow < -ConstantsNightscout.minimiumTimeBetweenTwoTreatmentSyncsInSeconds {
                    UserDefaults.standard.timeStampLatestNightscoutSyncRequest = .now
                    UserDefaults.standard.nightscoutSyncRequired = true
                }
            }
            
            // Reloads data and table.
            reload()
        }
    }
	
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard section < timelineDates.count else { return "" }
        let date = timelineDates[section].date

        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(ConstantsUI.dateFormatDayMonthYear)

        return formatter.string(from: date)
    }
	
    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let titleView = view as? UITableViewHeaderFooterView else {
            return
        }
		
        // Header background color
        titleView.tintColor = UIColor.gray
		
        // Set textcolor to white and increase font
        if let textLabel = titleView.textLabel {
            textLabel.textColor = UIColor.white
            textLabel.font = textLabel.font.withSize(16)
        }
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return 32.0
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        
        guard let item = timelineItemsByDate[timelineDates[indexPath.section]]?[indexPath.row] else { return }
        if case .context(let event) = item {
            let editor: AnyView = event.kind == .ate
                ? AnyView(AteContextEditView(event: event))
                : AnyView(ExerciseContextEditView(event: event))
            let controller = UIHostingController(rootView: editor)
            controller.overrideUserInterfaceStyle = .dark
            present(controller, animated: true)
        } else if case .treatment(let treatment) = item,
           treatment.treatmentType != .Basal,
           treatment.treatmentType != .SiteChange,
           treatment.treatmentType != .SensorStart,
           treatment.treatmentType != .PumpBatteryChange {
            performSegue(withIdentifier: TreatmentsViewController.SegueIdentifiers.TreatmentsToNewTreatmentsSegue.rawValue, sender: treatment)
        }
    }
}
