using System.Xml;
using System.Xml.Serialization;

public class DominantFactionChangeEventMessage : FactionEventMessage
{
    #region PolityId
    [XmlAttribute("PId")]
    public string PolityIdStr
    {
        get { return PolityId; }
        set { PolityId = value; }
    }
    [XmlIgnore]
    public Identifier PolityId;
    #endregion

    #region OriginalDominantFactionId
    [XmlAttribute("OFId")]
    public string OriginalDominantFactionIdStr
    {
        get { return OriginalDominantFactionId; }
        set { OriginalDominantFactionId = value; }
    }
    [XmlIgnore]
    public Identifier OriginalDominantFactionId;
    #endregion

    public DominantFactionChangeEventMessage()
    {
    }

    public DominantFactionChangeEventMessage(
        Polity polity,
        Faction originalDominantFaction,
        Faction newDominantFaction,
        long date)
        : base(newDominantFaction, DominantFactionChangeEventMessageId, date)
    {
        PolityId = polity.Id;
        OriginalDominantFactionId = originalDominantFaction.Id;
    }

    protected override string GenerateMessage()
    {
        PolityInfo polityInfo = World.GetPolityInfo(PolityId);
        FactionInfo originalDominantFactionInfo = World.GetFactionInfo(OriginalDominantFactionId);

        return FactionInfo.GetNameAndTypeStringBold() + " has become the dominant clan of " +
            polityInfo.GetNameAndTypeStringBold() + ", replacing " +
            originalDominantFactionInfo.GetNameAndTypeStringBold();
    }
}
