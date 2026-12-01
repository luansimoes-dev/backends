using System.Collections.Immutable;
using Google.Protobuf;
using Shogi.Benchmark.V1;
using ProtoBoard = Shogi.Benchmark.V1.Board;
using ProtoPieceType = Shogi.Benchmark.V1.PieceType;
using ProtoSide = Shogi.Benchmark.V1.Side;

namespace Shogi.Orleans;

internal enum Side
{
    Sente,
    Gote
}

internal enum PieceType
{
    King,
    Rook,
    Bishop,
    Gold,
    Silver,
    Knight,
    Lance,
    Pawn,
    PromotedRook,
    PromotedBishop,
    PromotedSilver,
    PromotedKnight,
    PromotedLance,
    PromotedPawn
}

internal readonly record struct Position(int Row, int Col)
{
    public bool IsInside => Row is >= 0 and < 9 && Col is >= 0 and < 9;
}

internal sealed record Piece(PieceType Type, Side Owner);

internal sealed class ShogiBoard
{
    private static readonly PieceType[] BackRank =
    [
        PieceType.Lance, PieceType.Knight, PieceType.Silver, PieceType.Gold, PieceType.King,
        PieceType.Gold, PieceType.Silver, PieceType.Knight, PieceType.Lance
    ];

    public ImmutableDictionary<Position, Piece> Squares { get; }
    public ImmutableDictionary<Side, ImmutableArray<PieceType>> Hands { get; }

    private ShogiBoard(
        ImmutableDictionary<Position, Piece> squares,
        ImmutableDictionary<Side, ImmutableArray<PieceType>> hands)
    {
        Squares = squares;
        Hands = hands;
    }

    public static ShogiBoard Initial()
    {
        var squares = ImmutableDictionary.CreateBuilder<Position, Piece>();
        for (var col = 0; col < 9; col++)
        {
            squares[new Position(0, col)] = new Piece(BackRank[col], Side.Gote);
            squares[new Position(2, col)] = new Piece(PieceType.Pawn, Side.Gote);
            squares[new Position(6, col)] = new Piece(PieceType.Pawn, Side.Sente);
            squares[new Position(8, col)] = new Piece(BackRank[col], Side.Sente);
        }

        squares[new Position(1, 1)] = new Piece(PieceType.Rook, Side.Gote);
        squares[new Position(1, 7)] = new Piece(PieceType.Bishop, Side.Gote);
        squares[new Position(7, 1)] = new Piece(PieceType.Bishop, Side.Sente);
        squares[new Position(7, 7)] = new Piece(PieceType.Rook, Side.Sente);
        return new ShogiBoard(squares.ToImmutable(), EmptyHands());
    }

    public static ShogiBoard FromProto(ProtoBoard board)
    {
        var squares = ImmutableDictionary.CreateBuilder<Position, Piece>();
        foreach (var square in board.Squares)
        {
            if (square.Position is null || square.Piece is null ||
                !TrySide(square.Piece.Owner, out var owner) ||
                !TryPieceType(square.Piece.Type, out var type))
            {
                continue;
            }

            var position = new Position(
                square.Position.Row <= 8 ? (int)square.Position.Row : -1,
                square.Position.Col <= 8 ? (int)square.Position.Col : -1);
            if (position.IsInside)
            {
                squares[position] = new Piece(type, owner);
            }
        }

        var hands = EmptyHands().ToBuilder();
        foreach (var hand in board.Hands)
        {
            if (!TrySide(hand.Owner, out var owner))
            {
                continue;
            }

            hands[owner] = hand.Pieces
                .Where(type => TryPieceType(type, out _))
                .Select(type => ToPieceType(type))
                .ToImmutableArray();
        }

        return new ShogiBoard(squares.ToImmutable(), hands.ToImmutable());
    }

    public Piece? Get(Position position) => Squares.GetValueOrDefault(position);
    public bool IsEmpty(Position position) => !Squares.ContainsKey(position);

    public bool InPromotionZone(Position position, Side owner) =>
        owner == Side.Sente ? position.Row <= 2 : position.Row >= 6;

    public bool MustPromote(Piece piece, Position destination) =>
        piece.Owner == Side.Sente
            ? (piece.Type is PieceType.Pawn or PieceType.Lance && destination.Row == 0) ||
              (piece.Type == PieceType.Knight && destination.Row <= 1)
            : (piece.Type is PieceType.Pawn or PieceType.Lance && destination.Row == 8) ||
              (piece.Type == PieceType.Knight && destination.Row >= 7);

    public bool CanPromote(Piece piece, Position from, Position to) =>
        IsPromotable(piece.Type) && (InPromotionZone(from, piece.Owner) || InPromotionZone(to, piece.Owner));

    public ShogiBoard Move(Position from, Position to, bool promote, out PieceType? captured)
    {
        var piece = Get(from) ?? throw new InvalidOperationException("No piece at source");
        var destination = Get(to);
        captured = destination is null ? null : Unpromote(destination.Type);
        var squares = Squares.Remove(from).SetItem(
            to,
            new Piece(promote || MustPromote(piece, to) ? Promote(piece.Type) : piece.Type, piece.Owner));
        var hands = Hands;
        if (captured.HasValue)
        {
            hands = hands.SetItem(piece.Owner, hands[piece.Owner].Add(captured.Value));
        }

        return new ShogiBoard(squares, hands);
    }

    public ShogiBoard Drop(PieceType type, Position to, Side owner)
    {
        var hand = Hands[owner];
        var index = hand.IndexOf(type);
        return new ShogiBoard(
            Squares.Add(to, new Piece(type, owner)),
            Hands.SetItem(owner, hand.RemoveAt(index)));
    }

    public ProtoBoard ToProto()
    {
        var board = new ProtoBoard();
        foreach (var (position, piece) in Squares.OrderBy(pair => pair.Key.Row).ThenBy(pair => pair.Key.Col))
        {
            board.Squares.Add(new Square
            {
                Position = new Shogi.Benchmark.V1.Position { Row = (uint)position.Row, Col = (uint)position.Col },
                Piece = new Shogi.Benchmark.V1.Piece
                {
                    Type = ToProto(piece.Type),
                    Owner = ToProto(piece.Owner)
                }
            });
        }

        foreach (var side in new[] { Side.Sente, Side.Gote })
        {
            var hand = new Hand
            {
                Owner = ToProto(side)
            };
            hand.Pieces.Add(Hands[side].OrderBy(type => (int)ToProto(type)).Select(ToProto));
            board.Hands.Add(hand);
        }

        return board;
    }

    public static ImmutableDictionary<Side, ImmutableArray<PieceType>> EmptyHands() =>
        ImmutableDictionary<Side, ImmutableArray<PieceType>>.Empty
            .Add(Side.Sente, ImmutableArray<PieceType>.Empty)
            .Add(Side.Gote, ImmutableArray<PieceType>.Empty);

    public static bool TrySide(ProtoSide proto, out Side side)
    {
        side = proto switch
        {
            ProtoSide.Sente => Side.Sente,
            ProtoSide.Gote => Side.Gote,
            _ => default
        };
        return proto is ProtoSide.Sente or ProtoSide.Gote;
    }

    public static bool TryPieceType(ProtoPieceType proto, out PieceType type)
    {
        type = proto switch
        {
            ProtoPieceType.King => PieceType.King,
            ProtoPieceType.Rook => PieceType.Rook,
            ProtoPieceType.Bishop => PieceType.Bishop,
            ProtoPieceType.Gold => PieceType.Gold,
            ProtoPieceType.Silver => PieceType.Silver,
            ProtoPieceType.Knight => PieceType.Knight,
            ProtoPieceType.Lance => PieceType.Lance,
            ProtoPieceType.Pawn => PieceType.Pawn,
            ProtoPieceType.PromotedRook => PieceType.PromotedRook,
            ProtoPieceType.PromotedBishop => PieceType.PromotedBishop,
            ProtoPieceType.PromotedSilver => PieceType.PromotedSilver,
            ProtoPieceType.PromotedKnight => PieceType.PromotedKnight,
            ProtoPieceType.PromotedLance => PieceType.PromotedLance,
            ProtoPieceType.PromotedPawn => PieceType.PromotedPawn,
            _ => default
        };
        return proto is >= ProtoPieceType.King and <= ProtoPieceType.PromotedPawn;
    }

    public static PieceType ToPieceType(ProtoPieceType proto) =>
        TryPieceType(proto, out var type) ? type : throw new ArgumentOutOfRangeException(nameof(proto));

    public static ProtoPieceType ToProto(PieceType type) => type switch
    {
        PieceType.King => ProtoPieceType.King,
        PieceType.Rook => ProtoPieceType.Rook,
        PieceType.Bishop => ProtoPieceType.Bishop,
        PieceType.Gold => ProtoPieceType.Gold,
        PieceType.Silver => ProtoPieceType.Silver,
        PieceType.Knight => ProtoPieceType.Knight,
        PieceType.Lance => ProtoPieceType.Lance,
        PieceType.Pawn => ProtoPieceType.Pawn,
        PieceType.PromotedRook => ProtoPieceType.PromotedRook,
        PieceType.PromotedBishop => ProtoPieceType.PromotedBishop,
        PieceType.PromotedSilver => ProtoPieceType.PromotedSilver,
        PieceType.PromotedKnight => ProtoPieceType.PromotedKnight,
        PieceType.PromotedLance => ProtoPieceType.PromotedLance,
        PieceType.PromotedPawn => ProtoPieceType.PromotedPawn,
        _ => ProtoPieceType.Unspecified
    };

    public static ProtoSide ToProto(Side? side) => side switch
    {
        Side.Sente => ProtoSide.Sente,
        Side.Gote => ProtoSide.Gote,
        _ => ProtoSide.Unspecified
    };

    public static Side Opponent(Side side) => side == Side.Sente ? Side.Gote : Side.Sente;

    public static bool IsPromotable(PieceType type) =>
        type is PieceType.Pawn or PieceType.Lance or PieceType.Knight or PieceType.Silver or PieceType.Bishop or PieceType.Rook;

    public static PieceType Promote(PieceType type) => type switch
    {
        PieceType.Pawn => PieceType.PromotedPawn,
        PieceType.Lance => PieceType.PromotedLance,
        PieceType.Knight => PieceType.PromotedKnight,
        PieceType.Silver => PieceType.PromotedSilver,
        PieceType.Bishop => PieceType.PromotedBishop,
        PieceType.Rook => PieceType.PromotedRook,
        _ => type
    };

    public static PieceType Unpromote(PieceType type) => type switch
    {
        PieceType.PromotedPawn => PieceType.Pawn,
        PieceType.PromotedLance => PieceType.Lance,
        PieceType.PromotedKnight => PieceType.Knight,
        PieceType.PromotedSilver => PieceType.Silver,
        PieceType.PromotedBishop => PieceType.Bishop,
        PieceType.PromotedRook => PieceType.Rook,
        _ => type
    };
}

internal static class Rules
{
    public static bool ValidMove(ShogiBoard board, Position from, Position to, Side player, bool promote)
    {
        if (!from.IsInside || !to.IsInside)
        {
            return false;
        }

        var piece = board.Get(from);
        var destination = board.Get(to);
        if (piece is null || piece.Owner != player ||
            (destination is not null && destination.Owner == player) ||
            !PieceCanReach(board, piece, from, to) ||
            (promote && !board.CanPromote(piece, from, to)))
        {
            return false;
        }

        var moved = board.Move(from, to, promote, out _);
        return !InCheck(moved, player);
    }

    public static bool ValidDrop(ShogiBoard board, PieceType type, Position to, Side player)
    {
        if (!to.IsInside || !board.IsEmpty(to) || !board.Hands[player].Contains(type))
        {
            return false;
        }

        if (type == PieceType.Pawn &&
            board.Squares.Any(pair => pair.Key.Col == to.Col && pair.Value.Owner == player && pair.Value.Type == PieceType.Pawn))
        {
            return false;
        }

        if (player == Side.Sente)
        {
            if (type is PieceType.Pawn or PieceType.Lance && to.Row == 0) return false;
            if (type == PieceType.Knight && to.Row <= 1) return false;
        }
        else
        {
            if (type is PieceType.Pawn or PieceType.Lance && to.Row == 8) return false;
            if (type == PieceType.Knight && to.Row >= 7) return false;
        }

        return !InCheck(board.Drop(type, to, player), player);
    }

    public static bool InCheck(ShogiBoard board, Side player)
    {
        var king = board.Squares.FirstOrDefault(pair => pair.Value.Owner == player && pair.Value.Type == PieceType.King);
        if (king.Value is null)
        {
            return false;
        }

        return board.Squares.Any(pair =>
            pair.Value.Owner != player && PieceCanReach(board, pair.Value, pair.Key, king.Key));
    }

    public static bool Checkmate(ShogiBoard board, Side player)
    {
        if (!InCheck(board, player))
        {
            return false;
        }

        foreach (var (from, piece) in board.Squares.Where(pair => pair.Value.Owner == player))
        {
            for (var row = 0; row < 9; row++)
            for (var col = 0; col < 9; col++)
            {
                var to = new Position(row, col);
                if (ValidMove(board, from, to, player, false) ||
                    (piece.Type is not PieceType.King and not PieceType.Gold &&
                     (board.InPromotionZone(from, player) || board.InPromotionZone(to, player)) &&
                     ValidMove(board, from, to, player, true)))
                {
                    return false;
                }
            }
        }

        foreach (var type in board.Hands[player].Distinct())
        for (var row = 0; row < 9; row++)
        for (var col = 0; col < 9; col++)
        {
            if (ValidDrop(board, type, new Position(row, col), player))
            {
                return false;
            }
        }

        return true;
    }

    private static bool PieceCanReach(ShogiBoard board, Piece piece, Position from, Position to)
    {
        var dr = to.Row - from.Row;
        var dc = to.Col - from.Col;
        var ar = Math.Abs(dr);
        var ac = Math.Abs(dc);
        return piece.Type switch
        {
            PieceType.Pawn => piece.Owner == Side.Sente ? dr == -1 && dc == 0 : dr == 1 && dc == 0,
            PieceType.Lance => (piece.Owner == Side.Sente ? dr < 0 && dc == 0 : dr > 0 && dc == 0) && ClearPath(board, from, to),
            PieceType.Knight => piece.Owner == Side.Sente ? dr == -2 && ac == 1 : dr == 2 && ac == 1,
            PieceType.Silver => piece.Owner == Side.Sente
                ? (dr == -1 && ac <= 1) || (dr == 1 && ac == 1)
                : (dr == 1 && ac <= 1) || (dr == -1 && ac == 1),
            PieceType.Gold or PieceType.PromotedPawn or PieceType.PromotedLance or PieceType.PromotedKnight or PieceType.PromotedSilver =>
                GoldMove(piece.Owner, dr, dc),
            PieceType.Bishop => ar == ac && ar > 0 && ClearPath(board, from, to),
            PieceType.Rook => ((dr == 0 && dc != 0) || (dc == 0 && dr != 0)) && ClearPath(board, from, to),
            PieceType.King => ar <= 1 && ac <= 1 && (ar != 0 || ac != 0),
            PieceType.PromotedBishop =>
                (ar == ac && ar > 0 && ClearPath(board, from, to)) ||
                (ar <= 1 && ac <= 1 && (ar != 0 || ac != 0)),
            PieceType.PromotedRook =>
                (((dr == 0 && dc != 0) || (dc == 0 && dr != 0)) && ClearPath(board, from, to)) ||
                (ar == 1 && ac == 1),
            _ => false
        };
    }

    private static bool GoldMove(Side owner, int dr, int dc) =>
        owner == Side.Sente
            ? (dr == -1 && dc == 0) || (dr == -1 && Math.Abs(dc) == 1) ||
              (dr == 0 && Math.Abs(dc) == 1) || (dr == 1 && dc == 0)
            : (dr == 1 && dc == 0) || (dr == 1 && Math.Abs(dc) == 1) ||
              (dr == 0 && Math.Abs(dc) == 1) || (dr == -1 && dc == 0);

    private static bool ClearPath(ShogiBoard board, Position from, Position to)
    {
        var rowStep = Math.Sign(to.Row - from.Row);
        var colStep = Math.Sign(to.Col - from.Col);
        var row = from.Row + rowStep;
        var col = from.Col + colStep;
        while (row != to.Row || col != to.Col)
        {
            if (board.Get(new Position(row, col)) is not null)
            {
                return false;
            }

            row += rowStep;
            col += colStep;
        }

        return from != to;
    }
}
